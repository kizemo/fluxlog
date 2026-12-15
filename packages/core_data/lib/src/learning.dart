// =============================================================================
// core_data · 学习仓储（schema v5 + v6 四列）
// =============================================================================
// 五张表：learning_category / learning_material / learning_section /
// learning_plan / learning_session。
//
// v6 只给 `learning_material` **加列**（favorite / source_url /
// downloaded_path / downloaded_at），不新增表、不改既有列。
// 收藏与已下载的读写见文件末尾「收藏 / 已下载」一节：
//   - 列表方法**只读**（一次 SELECT，不写库），返回真实命中的子集；
//   - 写方法写完**立即读回该行**再返回，调用方直接用它刷新界面；
//   - 「删除下载」只清库里的记录，**不删本地文件**（删文件是 UI 层的事）。
//
// B35 新增「分节进度」一节（逐片的「已学 / 未学」状态 + 手动标记已学）：
//   - 「已学」的判定 = 该 `(plan_id, section_id)` 下存在 `status = 'done'`
//     的日程 —— **不新增表、不新增列**，进度是派生量；
//   - 只读列表方法一次 SELECT 出全部分节与各自状态，**不写库**；
//   - 「标记已学」幂等：已有该分节日程 ⇒ 就地置 done 并写 `completed_at`；
//     没有 ⇒ 补一条 done 日程，绝不产生第二条同槽位的日程。
//
// 与既有仓储的三条**显式差异**（原因写在 tables.dart 五表定义上方）：
//   1. 学习数据本批不进同步白名单 ⇒ 五表没有 origin_device_id / rev /
//      deleted_at，因此这里**不写 oplog**，直接走 drift 写；
//   2. 没有 deleted_at ⇒ 「删除」一律是 archived = 1（归档），不做软删，
//      这样已经排进历史日程的行不会因为资料被清理而消失；
//   3. 没有硬外键 ⇒ 引用完整性（如 material.categoryId 是否存在）由本仓储
//      在这里校验，SQLite 不会替我们挡。
//
// `learning_section.minutes` 与 `learning_session.minutes` 的关系：
// 前者是预计时长，后者是**计划生成时刻的快照**。分节后续被改，已生成的日程
// 时长不跟着变 —— 否则回看历史时「那天学了多久」会随时漂移。
// =============================================================================

import 'package:core_db/core_db.dart' hide nowMillis;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart';

import 'repositories.dart';
import 'support.dart';

/// 学习计划状态（落库值见 `learning_plan_status_check` 约束）。
enum LearningPlanStatus {
  /// 生效中：会被 `ensureWeek` 物化成日程。
  active('active'),

  /// 暂停：保留已生成的日程，但不再往后排。
  paused('paused'),

  /// 已完成：该资料的每一节都已经被某条日程消费。
  ///
  /// 由 `ensureWeek` 自动置位，**不是**用户手点的「完成」。
  done('done'),

  /// 已归档：从活动计划列表里消失。
  archived('archived');

  const LearningPlanStatus(this.code);

  /// 落库字符串（与 CHECK 约束逐字一致）。
  final String code;

  /// 由落库字符串还原；未知值按 [archived] 处理。
  ///
  /// 兜底选 [archived] 而不是 [active]：未来版本新增的状态不该被本版本
  /// 当成「生效中」去排课 —— 少排是可见的，多排会污染日程。
  static LearningPlanStatus fromCode(String raw) {
    for (final status in values) {
      if (status.code == raw) {
        return status;
      }
    }
    return archived;
  }
}

/// 学习日程状态（落库值见 `learning_session_status_check` 约束）。
enum LearningSessionStatus {
  /// 已排期，未完成。
  planned('planned'),

  /// 已完成（打钩；同时写 `completed_at`）。
  done('done'),

  /// 用户主动跳过：仍占用该分节，不再重排。
  skipped('skipped');

  const LearningSessionStatus(this.code);

  /// 落库字符串（与 CHECK 约束逐字一致）。
  final String code;

  /// 由落库字符串还原；未知值按 [planned] 处理（= 未完成）。
  static LearningSessionStatus fromCode(String raw) {
    for (final status in values) {
      if (status.code == raw) {
        return status;
      }
    }
    return planned;
  }
}

/// `replaceSections` 的一行入参。
///
/// [id] 为 null 表示新行（由仓储生成 UUIDv7）；非 null 表示沿用既有行 ——
/// 这是「事务内 diff」能保住行 id、从而保住历史日程外键的**唯一凭据**。
final class LearningSectionDraft {
  /// 创建一行分节草稿。
  const LearningSectionDraft({
    required this.title,
    required this.minutes,
    this.id,
  });

  /// 既有行 id（新行为 null）。
  final String? id;

  /// 节名。
  final String title;

  /// 预计时长（分钟，必须 > 0）。
  final int minutes;
}

/// 一个学习计划的进度派生量（节数 / 分钟，原子地从一个查询出来）。
final class LearningPlanProgress {
  /// 创建进度快照。
  const LearningPlanProgress({
    required this.planId,
    required this.totalSections,
    required this.doneSections,
    required this.totalMinutes,
    required this.doneMinutes,
  });

  /// 计划 id。
  final String planId;

  /// 该计划涉及资料的分节总数（分母：来自 `learning_section`，稳定）。
  final int totalSections;

  /// 已完成分节数（分子：`status = 'done'` 的日程条数）。
  final int doneSections;

  /// 该资料全部预计分钟数。
  final int totalMinutes;

  /// 已完成分钟数（按日程快照累加）。
  final int doneMinutes;

  /// 剩余节数（不会为负）。
  int get remainingSections {
    final int left = totalSections - doneSections;
    return left < 0 ? 0 : left;
  }

  /// 是否已全部学完（无分节时视为未完成，避免空资料显示 100%）。
  bool get isComplete => totalSections > 0 && doneSections >= totalSections;

  /// 完成比例 0.0..1.0（分母为 0 时返回 0）。
  double get ratio => totalSections == 0 ? 0 : doneSections / totalSections;
}

/// 一片分节 + 它在某个计划下的学习状态。
///
/// 「已学」的判定口径 = 该 `(plan_id, section_id)` 下存在 `status = 'done'`
/// 的 `learning_session` 行 —— **沿用既有真源，不新增表、不新增列**
/// （进度是派生量，不是第二份账）。
final class LearningSectionProgress {
  /// 创建分节进度快照。
  const LearningSectionProgress({
    required this.sectionId,
    required this.title,
    required this.minutes,
    required this.sortOrder,
    required this.done,
  });

  /// 分节 id（`learning_section.id`）。
  final String sectionId;

  /// 分节标题（`learning_section.title`）。
  final String title;

  /// 分节时长（分钟，`learning_section.minutes`）。
  final int minutes;

  /// 资料内顺序（`learning_section.sort_order`）。
  final int sortOrder;

  /// 该计划下是否已有 `status = 'done'` 的日程。
  final bool done;
}

/// 学习仓储：分类 / 资料 / 分节 / 计划 / 日程五表的读写与聚合。
final class LearningRepository {
  /// 创建仓储。
  ///
  /// [planItems] / [reminders] 是 B90 新增的**可选**依赖：只有「学习计划勾了
  /// 提醒通道」时才会被用到（物化 `plan_item` + 写 `reminder`）。不给也能用 ——
  /// 既有的 `LearningRepository(db)` 调用方一字不改即可编译，且两通道都关时
  /// 学习模块的行为与 B90 之前**完全一致**（不建 plan_item、不写 reminder）。
  LearningRepository(
    this._db, {
    this.planItems,
    this.reminders,
  });

  final FluxLogDatabase _db;

  /// 计划条目仓储（可选注入；没注入时提醒物化会明确报错，不静默跳过）。
  final PlanItemRepository? planItems;

  /// 提醒仓储（可选注入，同上）。
  final ReminderRepository? reminders;

  // ---------------------------------------------------------------------------
  // 分类
  // ---------------------------------------------------------------------------

  /// 订阅分类（默认不含已归档，按 `sort_order`、`name` 升序）。
  Stream<List<LearningCategoryData>> watchCategories({
    bool includeArchived = false,
  }) {
    final query = _db.select(_db.learningCategory)
      ..where((t) {
        Expression<bool> filter = const Constant(true);
        if (!includeArchived) {
          filter = filter & t.archived.equals(0);
        }
        return filter;
      })
      ..orderBy(<OrderingTerm Function($LearningCategoryTable)>[
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.name),
      ]);
    return query.watch();
  }

  /// 新建（[id] 为 null）或更新分类；返回行 id。
  ///
  /// 分类名唯一由库层约束兜底，但这里先查一次：`ArgumentError` 的中文原因
  /// 比 SQLite 的 `UNIQUE constraint failed` 好读，界面直接可展示。
  Future<String> upsertCategory({
    String? id,
    required String name,
    int sortOrder = 0,
  }) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', '分类名不能为空');
    }

    final List<LearningCategoryData> sameName =
        await (_db.select(_db.learningCategory)
              ..where((t) => t.name.equals(trimmed)))
            .get();
    if (sameName.any((row) => row.id != id)) {
      throw ArgumentError.value(name, 'name', '分类名已存在');
    }

    final int ts = nowMillis();
    if (id == null) {
      final String rowId = uuidV7();
      await _db.into(_db.learningCategory).insert(
            LearningCategoryCompanion.insert(
              id: rowId,
              name: trimmed,
              sortOrder: Value<int>(sortOrder),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      return rowId;
    }

    await (_db.update(_db.learningCategory)
          ..where((t) => t.id.equals(id)))
        .write(
      LearningCategoryCompanion(
        name: Value<String>(trimmed),
        sortOrder: Value<int>(sortOrder),
        // 改名/改排序视作「重新启用」：否则归档后的分类永远改不回来。
        archived: const Value<int>(0),
        updatedAt: Value<int>(ts),
      ),
    );
    return id;
  }

  /// 归档分类（只动本行；其下资料保留，`archived` 各自独立）。
  Future<void> archiveCategory(String id) async {
    await (_db.update(_db.learningCategory)
          ..where((t) => t.id.equals(id)))
        .write(
      LearningCategoryCompanion(
        archived: const Value<int>(1),
        updatedAt: Value<int>(nowMillis()),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 资料
  // ---------------------------------------------------------------------------

  /// 订阅资料（可按分类过滤 —— 过滤在 SQL 侧完成，不在内存里 filter）。
  Stream<List<LearningMaterialData>> watchMaterials({
    String? categoryId,
    bool includeArchived = false,
  }) {
    final query = _db.select(_db.learningMaterial)
      ..where((t) {
        Expression<bool> filter = const Constant(true);
        if (categoryId != null) {
          filter = filter & t.categoryId.equals(categoryId);
        }
        if (!includeArchived) {
          filter = filter & t.archived.equals(0);
        }
        return filter;
      })
      ..orderBy(<OrderingTerm Function($LearningMaterialTable)>[
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.createdAt),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch();
  }

  /// 按 id 读一条资料（不存在返回 null）。
  Future<LearningMaterialData?> findMaterial(String id) {
    return (_db.select(_db.learningMaterial)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  /// 新建（[id] 为 null）或更新资料；返回行 id。
  ///
  /// 分类存在性在这里校验：五表不建硬外键，SQLite 不会挡悬空 categoryId。
  Future<String> upsertMaterial({
    String? id,
    required String categoryId,
    required String title,
    String? source,
    String? summary,
    int sortOrder = 0,
  }) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', '资料标题不能为空');
    }
    final LearningCategoryData? category =
        await (_db.select(_db.learningCategory)
              ..where((t) => t.id.equals(categoryId)))
            .getSingleOrNull();
    if (category == null) {
      throw ArgumentError.value(categoryId, 'categoryId', '分类不存在');
    }

    final int ts = nowMillis();
    if (id == null) {
      final String rowId = uuidV7();
      await _db.into(_db.learningMaterial).insert(
            LearningMaterialCompanion.insert(
              id: rowId,
              categoryId: categoryId,
              title: trimmed,
              source: Value<String?>(_emptyToNull(source)),
              summary: Value<String?>(_emptyToNull(summary)),
              sortOrder: Value<int>(sortOrder),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      return rowId;
    }

    await (_db.update(_db.learningMaterial)
          ..where((t) => t.id.equals(id)))
        .write(
      LearningMaterialCompanion(
        categoryId: Value<String>(categoryId),
        title: Value<String>(trimmed),
        source: Value<String?>(_emptyToNull(source)),
        summary: Value<String?>(_emptyToNull(summary)),
        sortOrder: Value<int>(sortOrder),
        archived: const Value<int>(0),
        updatedAt: Value<int>(ts),
      ),
    );
    return id;
  }

  /// 归档资料（其下分节与历史日程都保留）。
  Future<void> archiveMaterial(String id) async {
    await (_db.update(_db.learningMaterial)
          ..where((t) => t.id.equals(id)))
        .write(
      LearningMaterialCompanion(
        archived: const Value<int>(1),
        updatedAt: Value<int>(nowMillis()),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 收藏 / 已下载（schema v6 的 learning_material 四列）
  // ---------------------------------------------------------------------------

  /// 列出**已收藏**的资料（`favorite = 1`）。
  ///
  /// 只读方法：**一次 SELECT，绝不写库**（`updated_at` 不会被碰）。
  /// 返回的是**真实命中的子集**，不是「全量资料再在内存里 filter」——
  /// 右栏「收藏」模块直接渲染这个列表。
  ///
  /// 排序口径：`sort_order` → `title` → `id`（与 [listDownloaded] 同一口径）。
  Future<List<LearningMaterialData>> listFavorites() {
    return (_db.select(_db.learningMaterial)
          ..where((t) => t.favorite.equals(1))
          ..orderBy(_materialOrdering))
        .get();
  }

  /// 列出**已下载到本地**的资料（`downloaded_path IS NOT NULL`）。
  ///
  /// 只读方法：不写库。命中的每一行都真的记过一个本地文件路径。
  /// 排序口径与 [listFavorites] 相同（`sort_order` → `title` → `id`）。
  Future<List<LearningMaterialData>> listDownloaded() {
    return (_db.select(_db.learningMaterial)
          ..where((t) => t.downloadedPath.isNotNull())
          ..orderBy(_materialOrdering))
        .get();
  }

  /// 置位 / 取消收藏；写完**立即读回该行**并返回。
  ///
  /// [value] 为 true ⇒ `favorite = 1`；为 false ⇒ `favorite = 0`（取消收藏）。
  /// 返回的是读回后的那一行（含最新 `updated_at`），调用方可直接用它刷新界面。
  ///
  /// 资料不存在抛 [ArgumentError]：写完读不回行 ⇒ 抛错，不返回空壳行。
  Future<LearningMaterialData> setFavorite(
    String materialId, {
    required bool value,
  }) async {
    final int ts = nowMillis();
    await (_db.update(_db.learningMaterial)..where((t) => t.id.equals(materialId)))
        .write(
      LearningMaterialCompanion(
        favorite: Value<int>(value ? 1 : 0),
        updatedAt: Value<int>(ts),
      ),
    );
    return _readBackMaterial(materialId);
  }

  /// 记录「已下载到本地」；写完**立即读回该行**并返回。
  ///
  /// [localPath] 是下载后文件在本机的**绝对路径**；
  /// [downloadedAt] 是下载完成时刻（Unix 毫秒），不传则取当前时刻。
  ///
  /// **只写库，不碰本地文件**：文件由调用方（下载服务）自己写；
  /// 本方法只负责把「这份资料已经在本地了」这件事记下来。
  ///
  /// 资料不存在抛 [ArgumentError]；[localPath] 为空白串也抛（没有路径就等于没下载）。
  Future<LearningMaterialData> markDownloaded(
    String materialId, {
    required String localPath,
    int? downloadedAt,
  }) async {
    if (localPath.trim().isEmpty) {
      throw ArgumentError.value(localPath, 'localPath', '本地路径不能为空');
    }
    final int ts = nowMillis();
    await (_db.update(_db.learningMaterial)..where((t) => t.id.equals(materialId)))
        .write(
      LearningMaterialCompanion(
        downloadedPath: Value<String?>(localPath),
        downloadedAt: Value<int?>(downloadedAt ?? ts),
        updatedAt: Value<int>(ts),
      ),
    );
    return _readBackMaterial(materialId);
  }

  /// 清掉下载记录（`downloaded_path` 与 `downloaded_at` 一起置空）。
  ///
  /// **不删本地文件** —— 删文件是 UI 层（下载服务）的事，这里只管库里的记录。
  /// 幂等：资料不存在、或本来就没下载过，都不报错（与 [archiveMaterial] 同口径）。
  Future<void> clearDownload(String materialId) async {
    await (_db.update(_db.learningMaterial)..where((t) => t.id.equals(materialId)))
        .write(
      LearningMaterialCompanion(
        downloadedPath: const Value<String?>(null),
        downloadedAt: const Value<int?>(null),
        updatedAt: Value<int>(nowMillis()),
      ),
    );
  }

  /// 读回刚写完的资料行；读不到 ⇒ 资料不存在（抛错，不返回空壳行）。
  Future<LearningMaterialData> _readBackMaterial(String materialId) async {
    final LearningMaterialData? row = await findMaterial(materialId);
    if (row == null) {
      throw ArgumentError.value(materialId, 'materialId', '资料不存在');
    }
    return row;
  }

  /// 资料列表的统一排序口径：`sort_order` → `title` → `id`。
  ///
  /// 末位用 `id` 兜底 ⇒ 同一 `sort_order` 的两篇资料（默认就是 0）也有确定次序。
  static List<OrderingTerm Function($LearningMaterialTable)> get _materialOrdering =>
      <OrderingTerm Function($LearningMaterialTable)>[
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.title),
        (t) => OrderingTerm(expression: t.id),
      ];

  // ---------------------------------------------------------------------------
  // 分节
  // ---------------------------------------------------------------------------

  /// 订阅某份资料的分节（按 `sort_order`、`id` 升序）。
  Stream<List<LearningSectionData>> watchSections(String materialId) {
    final query = _db.select(_db.learningSection)
      ..where((t) => t.materialId.equals(materialId))
      ..orderBy(<OrderingTerm Function($LearningSectionTable)>[
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch();
  }

  /// 整体替换某份资料的分节列表，并重算 `learning_material.total_minutes`。
  ///
  /// 一个事务里做 diff：带 [LearningSectionDraft.id] 的行原地更新（保住行 id，
  /// 历史 `learning_session.section_id` 因此不会指向不存在的行），没有 id 的
  /// 插入新行，不在入参里的旧行删除。`sort_order` 一律按入参顺序重排。
  ///
  /// 至少 1 节、节名非空、分钟 > 0 —— 三条都在写库前抛 `ArgumentError`：
  /// 这些值直接进 `learning_section_minutes_check`，界面与仓储各挡一次。
  Future<void> replaceSections(
    String materialId,
    List<LearningSectionDraft> drafts,
  ) async {
    if (drafts.isEmpty) {
      throw ArgumentError.value(drafts, 'drafts', '至少需要 1 节');
    }
    for (final draft in drafts) {
      if (draft.title.trim().isEmpty) {
        throw ArgumentError.value(draft.title, 'title', '节名不能为空');
      }
      if (draft.minutes <= 0) {
        throw ArgumentError.value(draft.minutes, 'minutes', '节时长必须大于 0');
      }
    }
    final LearningMaterialData? material = await findMaterial(materialId);
    if (material == null) {
      throw ArgumentError.value(materialId, 'materialId', '资料不存在');
    }

    await _db.transaction(() async {
      final int ts = nowMillis();
      final List<LearningSectionData> existing = await (_db
              .select(_db.learningSection)
            ..where((t) => t.materialId.equals(materialId)))
          .get();
      final Set<String> kept = <String>{};

      for (var index = 0; index < drafts.length; index++) {
        final LearningSectionDraft draft = drafts[index];
        final String rowId = draft.id ?? uuidV7();
        kept.add(rowId);
        final bool hasRow = existing.any((row) => row.id == rowId);
        if (hasRow) {
          await (_db.update(_db.learningSection)
                ..where((t) => t.id.equals(rowId)))
              .write(
            LearningSectionCompanion(
              title: Value<String>(draft.title.trim()),
              minutes: Value<int>(draft.minutes),
              sortOrder: Value<int>(index),
              updatedAt: Value<int>(ts),
            ),
          );
        } else {
          await _db.into(_db.learningSection).insert(
                LearningSectionCompanion.insert(
                  id: rowId,
                  materialId: materialId,
                  title: draft.title.trim(),
                  minutes: draft.minutes,
                  sortOrder: index,
                  createdAt: ts,
                  updatedAt: ts,
                ),
              );
        }
      }

      for (final LearningSectionData row in existing) {
        if (kept.contains(row.id)) {
          continue;
        }
        await (_db.delete(_db.learningSection)
              ..where((t) => t.id.equals(row.id)))
            .go();
      }

      final int total = drafts.fold<int>(
        0,
        (sum, draft) => sum + draft.minutes,
      );
      await (_db.update(_db.learningMaterial)
            ..where((t) => t.id.equals(materialId)))
          .write(
        LearningMaterialCompanion(
          totalMinutes: Value<int>(total),
          updatedAt: Value<int>(ts),
        ),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 计划
  // ---------------------------------------------------------------------------

  /// 订阅生效中的计划（`status = 'active'`）。
  Stream<List<LearningPlanData>> watchActivePlans() {
    return _activePlansQuery().watch();
  }

  /// 读一次生效中的计划（非响应式；`ensureWeek` 与测试用）。
  Future<List<LearningPlanData>> listActivePlans() {
    return _activePlansQuery().get();
  }

  SimpleSelectStatement<$LearningPlanTable, LearningPlanData> _activePlansQuery() {
    return _db.select(_db.learningPlan)
      ..where((t) => t.status.equals(LearningPlanStatus.active.code))
      ..orderBy(<OrderingTerm Function($LearningPlanTable)>[
        (t) => OrderingTerm(expression: t.startDay),
        (t) => OrderingTerm(expression: t.id),
      ]);
  }

  /// 新建计划；返回行 id。
  ///
  /// 允许同一资料存在多个计划（工作日 15 分钟 + 周末 45 分钟）——
  /// 这是 b19-plan §6.2 的显式裁决，所以这里**不做唯一性拦截**。
  ///
  /// B90 新增三个**可选**命名形参（既有调用方一字不改）：
  /// · [notifyPc] / [notifyMobile]：排程时是否同时建 PC / 移动端提醒，默认都关；
  /// · [remindMinute]：每天的提醒时刻，**一天中的第几分钟 0..1439**
  ///   （与 `recurring_task.start_minute` 同口径）；null ⇒ 不定时，即
  ///   [ensureWeek] 不会为本计划生成任何 `plan_item`。
  Future<String> createPlan({
    required String materialId,
    required int weekdayMask,
    required int dailyMinutes,
    required String startDay,
    bool notifyPc = false,
    bool notifyMobile = false,
    int? remindMinute,
  }) async {
    if (!WeekdayMask.isValid(weekdayMask) || weekdayMask == WeekdayMask.none) {
      throw ArgumentError.value(weekdayMask, 'weekdayMask', '至少要选一个星期');
    }
    if (dailyMinutes <= 0) {
      throw ArgumentError.value(dailyMinutes, 'dailyMinutes', '每天时长必须大于 0 分钟');
    }
    if (parseIsoDate(startDay) == null) {
      throw ArgumentError.value(startDay, 'startDay', '必须是 YYYY-MM-DD');
    }
    if (remindMinute != null &&
        (remindMinute < 0 || remindMinute >= minutesPerDay)) {
      throw ArgumentError.value(
        remindMinute,
        'remindMinute',
        '提醒时刻必须在 0..1439（一天中的第几分钟）',
      );
    }
    final LearningMaterialData? material = await findMaterial(materialId);
    if (material == null) {
      throw ArgumentError.value(materialId, 'materialId', '资料不存在');
    }

    final int ts = nowMillis();
    final String rowId = uuidV7();
    await _db.into(_db.learningPlan).insert(
          LearningPlanCompanion.insert(
            id: rowId,
            materialId: materialId,
            weekdayMask: weekdayMask,
            dailyMinutes: dailyMinutes,
            startDay: startDay,
            status: LearningPlanStatus.active.code,
            createdAt: ts,
            updatedAt: ts,
            notifyPc: Value(notifyPc ? 1 : 0),
            notifyMobile: Value(notifyMobile ? 1 : 0),
            remindMinute: Value(remindMinute),
          ),
        );
    return rowId;
  }

  /// 改计划状态（暂停 / 恢复 / 归档）。
  ///
  /// 不撤已生成的日程：暂停只影响「后续」物化，这一点与循环任务的停用一致。
  Future<void> setPlanStatus(String id, LearningPlanStatus status) async {
    await (_db.update(_db.learningPlan)..where((t) => t.id.equals(id)))
        .write(
      LearningPlanCompanion(
        status: Value<String>(status.code),
        updatedAt: Value<int>(nowMillis()),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 日程（L5 / L6 的唯一落点）
  // ---------------------------------------------------------------------------

  /// 幂等物化一周的日程，返回**新建行数**。
  ///
  /// 算法（逐字按 b19-plan §4 的取节四步）：
  /// 1. 取所有 `status = 'active'` 的计划，只看 `[weekStartDay, +6]` 内
  ///    `weekday_mask` 命中、且 `day >= plan.start_day` 的日子；
  /// 2. 每一天按 `sort_order` 取该计划**尚未被任何日程消费**的分节，贪心累计
  ///    到 `>= daily_minutes` 为止（至少 1 节；不够就取剩余全部）；
  /// 3. 写 `learning_session`，用 `INSERT OR IGNORE` 靠
  ///    `learning_session_slot_unique (plan_id, day, section_id)` 兜幂等；
  /// 4. 该资料的分节全部被消费 ⇒ 计划置 `done`。
  ///
  /// 「消费」= 已被某条日程占用（含 `skipped`）：跳过等于放弃这一节，
  /// 不再重排，否则每周都会把跳过的节又推回来。
  ///
  /// 整体一个事务：中途抛错不留半周日程。
  /// 日期一律用本地日 key（`isoDate`），禁止 UTC。
  Future<int> ensureWeek(String weekStartDay) async {
    final DateTime? start = parseIsoDate(weekStartDay);
    if (start == null) {
      throw ArgumentError.value(weekStartDay, 'weekStartDay', '必须是 YYYY-MM-DD');
    }
    final List<String> days = <String>[
      for (var offset = 0; offset < 7; offset++)
        isoDate(DateTime(start.year, start.month, start.day + offset)),
    ];
    final String weekEnd = days.last;
    final int ts = nowMillis();
    var inserted = 0;

    await _db.transaction(() async {
      final List<LearningPlanData> plans = await listActivePlans();
      for (final LearningPlanData plan in plans) {
        // 计划尚未开始：整周都在 start_day 之前，直接跳过。
        if (plan.startDay.compareTo(weekEnd) > 0) {
          continue;
        }

        final List<LearningSectionData> sections = await (_db
                .select(_db.learningSection)
              ..where((t) => t.materialId.equals(plan.materialId))
              ..orderBy(<OrderingTerm Function($LearningSectionTable)>[
                (t) => OrderingTerm(expression: t.sortOrder),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
        if (sections.isEmpty) {
          continue;
        }

        final List<LearningSessionData> consumed = await (_db
                .select(_db.learningSession)
              ..where((t) => t.planId.equals(plan.id)))
            .get();
        final Set<String> used = <String>{
          for (final LearningSessionData session in consumed) session.sectionId,
        };
        final List<LearningSectionData> pending = sections
            .where((section) => !used.contains(section.id))
            .toList(growable: false);

        // 当天**已排**的节数与分钟：`daily_minutes` 是「这一天的总量」，
        // 不是「每次调用再排这么多」。缺了这一段，同一周调第二次就会把
        // 当天的配额再排一遍 —— 幂等只在「一周刚好排完」时成立，那等于没保证。
        final Map<String, int> dayMinutes = <String, int>{};
        final Map<String, int> dayCount = <String, int>{};
        for (final LearningSessionData session in consumed) {
          dayMinutes[session.day] =
              (dayMinutes[session.day] ?? 0) + session.minutes;
          dayCount[session.day] = (dayCount[session.day] ?? 0) + 1;
        }

        var cursor = 0;
        for (final String day in days) {
          if (cursor >= pending.length) {
            break;
          }
          if (day.compareTo(plan.startDay) < 0) {
            continue;
          }
          final DateTime? parsedDay = parseIsoDate(day);
          if (parsedDay == null) {
            continue;
          }
          if (!WeekdayMask.includes(plan.weekdayMask, parsedDay.weekday)) {
            continue;
          }

          var minutes = dayMinutes[day] ?? 0;
          var sortOrder = dayCount[day] ?? 0;
          if (sortOrder > 0 && minutes >= plan.dailyMinutes) {
            continue;
          }

          while (cursor < pending.length &&
              (sortOrder == 0 || minutes < plan.dailyMinutes)) {
            final LearningSectionData section = pending[cursor];
            cursor++;
            await _db.into(_db.learningSession).insert(
                  LearningSessionCompanion.insert(
                    id: uuidV7(),
                    planId: plan.id,
                    day: day,
                    sectionId: section.id,
                    minutes: section.minutes,
                    sortOrder: sortOrder,
                    status: LearningSessionStatus.planned.code,
                    createdAt: ts,
                    updatedAt: ts,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
            minutes += section.minutes;
            sortOrder++;
            inserted++;
          }
        }

        // D-4：只有「设了提醒时刻 + 勾了任一通道」才把本周会话镜像进计划。
        // 两个通道都关时这一整块不进 —— 学习模块的行数与内容与 B90 之前一致。
        if (plan.remindMinute != null &&
            (plan.notifyPc != 0 || plan.notifyMobile != 0)) {
          await _syncLearningPlanItems(
            plan: plan,
            days: days,
            sections: sections,
          );
        }

        if (cursor >= pending.length) {
          await (_db.update(_db.learningPlan)
                ..where((t) => t.id.equals(plan.id)))
              .write(
            LearningPlanCompanion(
              status: Value<String>(LearningPlanStatus.done.code),
              updatedAt: Value<int>(ts),
            ),
          );
        }
      }
    });

    return inserted;
  }

  /// 把本周的学习会话镜像成 `plan_item` + `reminder`（D-4）。
  ///
  /// 只在「学习计划设了提醒时刻**且**勾了任一通道」时被 [ensureWeek] 调用：
  /// 两个通道都关时整块不进，学习模块与 B90 之前逐字一致（不生成 plan_item、
  /// 不写 reminder）。
  ///
  /// `source_type` 取 `manual`：`plan_item.source_type` 的 CHECK 在 v1 冻结
  /// （只允许 `manual/todo/habit/project/increment`），`'learning'` 会直接
  /// 违反约束；学习来源的权威标注记在
  /// `origin_ref = 'learning:<materialId>:<sectionId>'`（与回填行同一口径）。
  ///
  /// 幂等键 = `date + origin_ref + deleted_at IS NULL`：命中就复用该行 id、
  /// 只把 reminder 对齐到该行现有时刻，绝不造第二条计划行。
  Future<void> _syncLearningPlanItems({
    required LearningPlanData plan,
    required List<String> days,
    required List<LearningSectionData> sections,
  }) async {
    final PlanItemRepository? planItemsRepo = planItems;
    final ReminderRepository? remindersRepo = reminders;
    if (planItemsRepo == null || remindersRepo == null) {
      throw StateError(
        '学习计划开启了提醒，但 LearningRepository 未注入 planItems / reminders',
      );
    }
    final int remindMinute = plan.remindMinute!;

    final List<LearningSessionData> sessions = await (_db
            .select(_db.learningSession)
          ..where(
            (t) =>
                t.planId.equals(plan.id) &
                t.day.isBiggerOrEqualValue(days.first) &
                t.day.isSmallerOrEqualValue(days.last),
          )
          ..orderBy(<OrderingTerm Function($LearningSessionTable)>[
            (t) => OrderingTerm(expression: t.day),
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.id),
          ]))
        .get();
    if (sessions.isEmpty) {
      return;
    }

    final Map<String, LearningSectionData> sectionsById =
        <String, LearningSectionData>{
      for (final LearningSectionData section in sections) section.id: section,
    };
    final LearningMaterialData? material =
        await (_db.select(_db.learningMaterial)
              ..where((t) => t.id.equals(plan.materialId)))
            .getSingleOrNull();
    final String materialTitle = material?.title ?? '';

    // 同一天可能排多节：第 n 节从「提醒时刻 + 前面各节分钟数」开始，按
    // `sort_order` 贪心堆叠。同一份数据每次算出的时刻相同 ⇒ 幂等。
    final Map<String, int> dayCursor = <String, int>{};
    for (final LearningSessionData session in sessions) {
      final int offset = dayCursor[session.day] ?? 0;
      final int plannedStart = remindMinute + offset;
      final int plannedEnd = plannedStart + session.minutes;
      dayCursor[session.day] = offset + session.minutes;

      final LearningSectionData? section = sectionsById[session.sectionId];
      final String originRef =
          'learning:${plan.materialId}:${session.sectionId}';
      final String title =
          materialTitle.isEmpty ? (section?.title ?? '') : materialTitle;

      final PlanItemData? existing = await (_db.select(_db.planItem)
            ..where(
              (t) =>
                  t.date.equals(session.day) &
                  t.originRef.equals(originRef) &
                  t.deletedAt.isNull(),
            )
            ..limit(1))
          .getSingleOrNull();

      final String planItemId;
      final int anchorStart;
      if (existing != null) {
        planItemId = existing.id;
        anchorStart = existing.plannedStart ?? plannedStart;
      } else {
        planItemId = await planItemsRepo.createScheduled(
          date: session.day,
          title: title,
          detail: section?.title ?? '',
          plannedStart: plannedStart,
          plannedEnd: plannedEnd,
          estMinutes: session.minutes,
          sourceId: plan.materialId,
          sourceType: 'manual',
          originRef: originRef,
        );
        anchorStart = plannedStart;
      }

      final int? remindAt =
          remindAtMillis(date: session.day, startMinute: anchorStart);
      if (remindAt == null) {
        continue;
      }
      await remindersRepo.upsertForPlanItem(
        planItemId: planItemId,
        remindAt: remindAt,
        notifyPc: plan.notifyPc != 0,
        notifyMobile: plan.notifyMobile != 0,
      );
    }
  }

  /// 订阅一周的日程（`[weekStartDay, +6]`，按 day、sort_order、id 升序）。
  Stream<List<LearningSessionData>> watchWeek(String weekStartDay) {
    final DateTime? start = parseIsoDate(weekStartDay);
    if (start == null) {
      throw ArgumentError.value(weekStartDay, 'weekStartDay', '必须是 YYYY-MM-DD');
    }
    final String weekEnd =
        isoDate(DateTime(start.year, start.month, start.day + 6));
    final query = _db.select(_db.learningSession)
      ..where(
        (t) =>
            t.day.isBiggerOrEqualValue(weekStartDay) &
            t.day.isSmallerOrEqualValue(weekEnd),
      )
      ..orderBy(<OrderingTerm Function($LearningSessionTable)>[
        (t) => OrderingTerm(expression: t.day),
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch();
  }

  /// 订阅某一天的日程（右轨「今天」段）。
  Stream<List<LearningSessionData>> watchDay(String day) {
    final query = _db.select(_db.learningSession)
      ..where((t) => t.day.equals(day))
      ..orderBy(<OrderingTerm Function($LearningSessionTable)>[
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch();
  }

  /// 改日程状态；`done` 时写 `completed_at`，其余状态清空它。
  ///
  /// **不回写 `learning_plan`**：进度是派生量（见 [watchPlanProgress]），
  /// 回写会造出第二个真源。
  Future<void> setSessionStatus(
    String id,
    LearningSessionStatus status,
  ) async {
    final int ts = nowMillis();
    await (_db.update(_db.learningSession)..where((t) => t.id.equals(id)))
        .write(
      LearningSessionCompanion(
        status: Value<String>(status.code),
        completedAt: Value<int?>(
          status == LearningSessionStatus.done ? ts : null,
        ),
        updatedAt: Value<int>(ts),
      ),
    );
  }

  /// 改期：把一条日程挪到 [newDay]（L6 拖拽）。
  ///
  /// 只动 `day`；`status` / `completed_at` 不变 —— 改期不改变「学没学完」
  /// 这件事。目标日重名冲突由 `learning_session_slot_unique` 兜底。
  Future<void> rescheduleSession(String id, String newDay) async {
    if (parseIsoDate(newDay) == null) {
      throw ArgumentError.value(newDay, 'newDay', '必须是 YYYY-MM-DD');
    }
    await (_db.update(_db.learningSession)..where((t) => t.id.equals(id)))
        .write(
      LearningSessionCompanion(
        day: Value<String>(newDay),
        updatedAt: Value<int>(nowMillis()),
      ),
    );
  }

  /// 把某资料某分节在某天的「已学」日程退回未学（B48：删回填行时连带撤销）。
  ///
  /// 为什么按 `material_id` 找计划、而不是按 `plan_id`：网格里那行 `plan_item`
  /// 的 `origin_ref` 只存 `learning:<materialId>:<sectionId>`，**不含 plan_id**。
  /// 同一份资料可以同时挂多个计划（归档 / 暂停 / 进行中各一份），它们的 done
  /// 日程都得撤 —— 否则删掉回填行后「已学 3/7 节」还留着那一条。
  ///
  /// 只动 `status = 'done'` 的行：`planned` / `skipped` 本来就没有「学过」这件事，
  /// 改了等于把用户排好的日程抹平。
  ///
  /// 只动**当天**那条：同一分节在别的日子已学是另一件事，不能连带清掉。
  ///
  /// 幂等：查不到 done 行就返回 0，不插行、不抛错 —— 重复删同一条回填行不会
  /// 造出第二条记录。返回实际退回的日程条数。
  ///
  /// `learning_session` **不在**同步白名单里（见 `oplog_writer.dart` 的
  /// `_assertSyncedTable`），所以这里直接 drift 写、不落 oplog —— 与
  /// [setSessionStatus] / [markSectionDone] 同口径：学习五表只保证本机一致。
  Future<int> unmarkSectionDone({
    required String materialId,
    required String sectionId,
    required String day,
  }) async {
    if (parseIsoDate(day) == null) {
      throw ArgumentError.value(day, 'day', '必须是 YYYY-MM-DD');
    }
    final List<LearningPlanData> plans = await (_db.select(_db.learningPlan)
          ..where((t) => t.materialId.equals(materialId)))
        .get();
    if (plans.isEmpty) {
      return 0;
    }
    final List<String> planIds =
        plans.map((LearningPlanData plan) => plan.id).toList(growable: false);
    final int ts = nowMillis();
    return (_db.update(_db.learningSession)..where(
          (t) =>
              t.planId.isIn(planIds) &
              t.day.equals(day) &
              t.sectionId.equals(sectionId) &
              t.status.equals(LearningSessionStatus.done.code),
        ))
        .write(
      LearningSessionCompanion(
        status: Value<String>(LearningSessionStatus.planned.code),
        completedAt: const Value<int?>(null),
        updatedAt: Value<int>(ts),
      ),
    );
  }

  /// 订阅单个计划的进度派生量（节数 / 分钟）。
  ///
  /// 分母取自**该计划所属资料的分节表**（而不是已排出的日程条数）：日程会随
  /// 每周物化而增加，拿它当分母会让「已学 3/7 节」的分母一路长胖。
  /// 一条 SQL 同时取四个聚合 ⇒ 一条 drift 流，节数与分钟永远同一快照。
  Stream<LearningPlanProgress> watchPlanProgress(String planId) {
    final query = _db.customSelect(
      'SELECT '
      '  (SELECT COUNT(*) FROM learning_section WHERE material_id IN '
      '     (SELECT material_id FROM learning_plan WHERE id = ?)) '
      '     AS total_sections, '
      '  (SELECT COALESCE(SUM(minutes), 0) FROM learning_section WHERE material_id IN '
      '     (SELECT material_id FROM learning_plan WHERE id = ?)) '
      '     AS total_minutes, '
      "  (SELECT COUNT(*) FROM learning_session WHERE plan_id = ? AND status = 'done') "
      '     AS done_sections, '
      "  (SELECT COALESCE(SUM(minutes), 0) FROM learning_session WHERE plan_id = ? AND status = 'done') "
      '     AS done_minutes',
      variables: <Variable<Object>>[
        Variable<String>(planId),
        Variable<String>(planId),
        Variable<String>(planId),
        Variable<String>(planId),
      ],
      readsFrom: {
        _db.learningSection,
        _db.learningPlan,
        _db.learningSession,
      },
    );
    return query.watchSingle().map(
          (row) => LearningPlanProgress(
            planId: planId,
            totalSections: row.read<int>('total_sections'),
            doneSections: row.read<int>('done_sections'),
            totalMinutes: row.read<int>('total_minutes'),
            doneMinutes: row.read<int>('done_minutes'),
          ),
        );
  }

  // ---------------------------------------------------------------------------
  // 分节进度（B35：逐片「已学 / 未学」状态 + 手动标记已学）
  // ---------------------------------------------------------------------------

  /// 订阅某计划在某资料下的全部分节 + 学习状态（按 `sort_order` 升序）。
  ///
  /// 「已学」的判定口径 = 该 `(plan_id, section_id)` 下存在 `status = 'done'`
  /// 的日程 —— 与 [watchPlanProgress] 的分子同源，**不新增表、不新增列**。
  ///
  /// 只读方法：**绝不写库**（分节行与日程行都不碰）。
  /// 一条 SQL 出全部分节与各自状态 ⇒ 一条 drift 流；分节表与日程表任一变动
  /// 都会推新快照（`readsFrom` 覆盖这两张表）。
  ///
  /// 分节是**资料**的（不是计划的）⇒ 计划还不存在时仍列得出来，只是
  /// 「已学」全为 false；资料不存在才是空列表。
  Stream<List<LearningSectionProgress>> watchSectionProgress(
    String planId,
    String materialId,
  ) {
    return _sectionProgressQuery(planId, materialId).watch().map(
          (List<QueryRow> rows) => rows
              .map(_sectionProgressOf)
              .toList(growable: false),
        );
  }

  /// 读一次某计划在某资料下的全部分节 + 学习状态（按 `sort_order` 升序）。
  ///
  /// 只读方法：不写库。与 [watchSectionProgress] 共用同一条 SQL
  /// ⇒ 两个口径逐字一致。
  ///
  /// 分节是**资料**的（不是计划的）⇒ 计划还不存在时仍列得出来，只是
  /// 「已学」全为 false；资料不存在才是空列表。
  Future<List<LearningSectionProgress>> listSectionProgress(
    String planId,
    String materialId,
  ) async {
    final List<QueryRow> rows =
        await _sectionProgressQuery(planId, materialId).get();
    return rows.map(_sectionProgressOf).toList(growable: false);
  }

  /// 把某分节标记为「已学」。
  ///
  /// 已有该分节（`plan_id` + `section_id`）的日程 ⇒ 把那条日程置 `done`
  /// 并写 `completed_at`；**不再插第二条**（无论原状态是 planned / done /
  /// skipped）。
  /// 没有 ⇒ 补一条 `done` 日程：
  ///   - `day` = 传入值，缺省**今天**（本地日历日 `YYYY-MM-DD`）；
  ///   - `minutes` = 该分节的时长（快照口径，与 [ensureWeek] 一致）；
  ///   - `sort_order` = 该 `(plan_id, day)` 下**已有**的日程条数。
  ///
  /// 幂等：重复调用不会产生第二条同 `(plan_id, day, section_id)` 的日程
  /// —— 本方法先查后写，`learning_session_slot_unique` 再兜一道底。
  ///
  /// 写入后**立即可读回**：[listSectionProgress] 里该分节的 `done` 立刻为 true。
  ///
  /// 五表不建硬外键 ⇒ 引用完整性在这里校验（计划 / 分节必须在库里，
  /// 且分节得属于该计划的资料），否则会插进一条指向幽灵的日程。
  Future<void> markSectionDone({
    required String planId,
    required String sectionId,
    String? day,
  }) async {
    final String targetDay = day ?? today();
    if (parseIsoDate(targetDay) == null) {
      throw ArgumentError.value(targetDay, 'day', '必须是 YYYY-MM-DD');
    }

    final LearningPlanData? plan = await (_db.select(_db.learningPlan)
          ..where((t) => t.id.equals(planId)))
        .getSingleOrNull();
    if (plan == null) {
      throw ArgumentError.value(planId, 'planId', '计划不存在');
    }
    final LearningSectionData? section = await (_db.select(_db.learningSection)
          ..where((t) => t.id.equals(sectionId)))
        .getSingleOrNull();
    if (section == null) {
      throw ArgumentError.value(sectionId, 'sectionId', '分节不存在');
    }
    if (section.materialId != plan.materialId) {
      throw ArgumentError.value(
        sectionId,
        'sectionId',
        '分节不属于该计划的资料',
      );
    }

    final int ts = nowMillis();
    await _db.transaction(() async {
      final List<LearningSessionData> existing = await (_db
              .select(_db.learningSession)
            ..where(
              (t) => t.planId.equals(planId) & t.sectionId.equals(sectionId),
            ))
          .get();
      if (existing.isNotEmpty) {
        for (final LearningSessionData row in existing) {
          if (row.status == LearningSessionStatus.done.code &&
              row.completedAt != null) {
            // 已经打钩 ⇒ 一行都不改（幂等：重复调用不产生副作用）。
            continue;
          }
          await (_db.update(_db.learningSession)
                ..where((t) => t.id.equals(row.id)))
              .write(
            LearningSessionCompanion(
              status: Value<String>(LearningSessionStatus.done.code),
              completedAt: Value<int?>(ts),
              updatedAt: Value<int>(ts),
            ),
          );
        }
        return;
      }

      final int dayCount = (await (_db.select(_db.learningSession)
                ..where(
                  (t) => t.planId.equals(planId) & t.day.equals(targetDay),
                ))
              .get())
          .length;
      await _db.into(_db.learningSession).insert(
            LearningSessionCompanion.insert(
              id: uuidV7(),
              planId: planId,
              day: targetDay,
              sectionId: sectionId,
              minutes: section.minutes,
              sortOrder: dayCount,
              status: LearningSessionStatus.done.code,
              completedAt: Value<int?>(ts),
              createdAt: ts,
              updatedAt: ts,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    });
  }

  /// 分节进度的统一查询（列表与订阅共用同一条 SQL）。
  ///
  /// 「已学」用**相关子查询逐分节**算 ⇒ 某个分节没有 done 日程时它的
  /// `done` 必然是 false，不会被别的分节的 done 日程「带」成 true。
  Selectable<QueryRow> _sectionProgressQuery(
    String planId,
    String materialId,
  ) {
    return _db.customSelect(
      'SELECT '
      '  s.id AS section_id, '
      '  s.title AS title, '
      '  s.minutes AS minutes, '
      '  s.sort_order AS sort_order, '
      '  (SELECT COUNT(*) FROM learning_session '
      "     WHERE plan_id = ? AND section_id = s.id AND status = 'done') "
      '     AS done_count '
      'FROM learning_section s '
      'WHERE s.material_id = ? '
      'ORDER BY s.sort_order ASC, s.id ASC',
      variables: <Variable<Object>>[
        Variable<String>(planId),
        Variable<String>(materialId),
      ],
      readsFrom: {
        _db.learningSection,
        _db.learningSession,
      },
    );
  }

  /// 把一行查询结果读成分节进度。
  static LearningSectionProgress _sectionProgressOf(QueryRow row) {
    return LearningSectionProgress(
      sectionId: row.read<String>('section_id'),
      title: row.read<String>('title'),
      minutes: row.read<int>('minutes'),
      sortOrder: row.read<int>('sort_order'),
      done: row.read<int>('done_count') > 0,
    );
  }

  /// 把空串归一成 null（`source` / `summary` 是「可空」而不是「可空或空串」）。
  static String? _emptyToNull(String? raw) {
    if (raw == null) {
      return null;
    }
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}