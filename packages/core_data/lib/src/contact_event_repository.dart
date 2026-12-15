// =============================================================================
// core_data · 联系人纪念日仓储（schema v14，B94）
// =============================================================================
// 表 `contact_event` 是一张**同步表**（有 `origin_device_id` / `rev` /
// `deleted_at`），因此所有写操作都走 `OplogWriter.writeWithOplog`，业务写入与
// oplog 同事务；删除一律软删（写 `deleted_at` 墓碑），绝不物理删除。
//
// 数据来源是「通讯录导入」：同一个人同一种事件（`contact_key` + `event_type`）
// 只应有一行，所以 upsert 的幂等键就是这条 UNIQUE
// （`contact_event_contact_event_type_unique`）。
//
// 导入**不覆盖用户设置**：`notify_pc` / `notify_mobile` / `remind_minute` 是用户
// 在应用里点出来的，重复导入通讯录只能更新姓名与月日，不能把提醒关掉。
// =============================================================================

// `hide`：`core_db` 的表类 `ContactEvent` 与 `core_domain` 的实体同名。
// 本文件对外的返回类型是**领域实体**（UI 只认 core_domain 的类型），
// 表类只出现在 `_db.contactEvent` / `ContactEventData` / `ContactEventCompanion`。
import 'package:core_db/core_db.dart' hide ContactEvent, nowMillis;
import 'package:core_domain/core_domain.dart' as domain;
import 'package:drift/drift.dart';

import 'support.dart';

/// 合法的纪念日事件类型（封闭集合，与派工书 A4 一致）。
///
/// 新增类型必须同时改：
///   - 本集合；
///   - 导入侧的映射（通讯录字段 → `eventType`）；
///   - W2 的 l10n 文案。
const Set<String> kContactEventTypes = <String>{'birthday', 'anniversary'};

/// 联系人纪念日仓储：导入（upsert）/ 查询 / 提醒设置 / 软删。
class ContactEventRepository {
  /// 创建仓储。
  ///
  /// [oplog] 必须与 [db] 指向同一个库，否则账本与本表会落在不同事务里。
  ContactEventRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 导入 / 更新一条纪念日（按 `(contact_key, event_type)` 幂等 upsert）。
  ///
  /// 行为：
  ///   - 查不到 ⇒ 插入一行，`notify_pc` / `notify_mobile` 取表默认（0）、
  ///     `remind_minute` 为 null（= 不提醒），即**导入不带任何提醒**；
  ///   - 查得到 ⇒ 只改 `contact_name` / `month` / `day` / `year` / `source_ref`，
  ///     并清掉 `deleted_at`（软删过的行复活，不新插，UNIQUE 不会炸）；
  ///     **不动用户设过的三个提醒字段**；
  ///   - 改完与库里逐字段相同且没有墓碑 ⇒ 不写库、不涨 `rev`、不记 oplog
  ///     （通讯录反复导入不该制造账本噪声）。
  ///
  /// [year] 为 null = 每年重复；[sourceRef] 为 null = 清除来源引用
  /// （导入方不再声明来源时不该留着旧值）。
  ///
  /// 非法入参抛 [ArgumentError]：`eventType` 不在 [kContactEventTypes]、
  /// `month` 不在 1..12、`day` 不在 1..31。
  /// `month/day` 只做区间校验，不校验「该月是否真有这一天」—— 2 月 29 日的生日
  /// 对平年同样成立，且派工书只要求区间校验。
  Future<void> upsertFromContact({
    required String contactKey,
    required String contactName,
    required String eventType,
    required int month,
    required int day,
    int? year,
    String? sourceRef,
  }) async {
    if (contactKey.isEmpty) {
      throw ArgumentError.value(contactKey, 'contactKey', '不能为空');
    }
    if (!kContactEventTypes.contains(eventType)) {
      throw ArgumentError.value(
        eventType,
        'eventType',
        '只接受 ${kContactEventTypes.join(' / ')}',
      );
    }
    _requireMonthDay(month, day);

    final now = nowMillis();
    final existing = await _rowOfKey(contactKey, eventType);

    if (existing == null) {
      final id = uuidV7();
      final deviceId = await _oplog.resolveDeviceId();
      await _oplog.writeWithOplog<void>(
        table: TableNames.contactEvent,
        id: id,
        changedFields: <String, Object?>{
          'contact_key': contactKey,
          'contact_name': contactName,
          'event_type': eventType,
          'month': month,
          'day': day,
          'year': year,
          'source_ref': sourceRef,
          'created_at': now,
          'updated_at': now,
          'origin_device_id': deviceId,
          'rev': 0,
        },
        write: () => _db.into(_db.contactEvent).insert(
              ContactEventCompanion.insert(
                id: id,
                contactKey: contactKey,
                contactName: contactName,
                eventType: eventType,
                month: month,
                day: day,
                year: Value(year),
                sourceRef: Value(sourceRef),
                createdAt: now,
                updatedAt: now,
                originDeviceId: deviceId,
              ),
            ),
      );
      return;
    }

    final revived = existing.deletedAt != null;
    final changed = <String, Object?>{};
    void diff(String column, Object? next, Object? current) {
      if (next != current) {
        changed[column] = next;
      }
    }

    diff('contact_name', contactName, existing.contactName);
    diff('month', month, existing.month);
    diff('day', day, existing.day);
    diff('year', year, existing.year);
    diff('source_ref', sourceRef, existing.sourceRef);
    if (revived) {
      changed['deleted_at'] = null;
    }
    if (changed.isEmpty) {
      // 完全幂等：同一份通讯录再导一次不产生任何写入。
      return;
    }

    final nextRev = existing.rev + 1;
    changed['updated_at'] = now;
    changed['rev'] = nextRev;
    await _oplog.writeWithOplog<void>(
      table: TableNames.contactEvent,
      id: existing.id,
      changedFields: changed,
      write: () => (_db.update(_db.contactEvent)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        ContactEventCompanion(
          contactName: Value(contactName),
          month: Value(month),
          day: Value(day),
          year: Value(year),
          sourceRef: Value(sourceRef),
          deletedAt: revived ? const Value(null) : const Value.absent(),
          updatedAt: Value(now),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  /// 全部未删除的纪念日，按 `contact_name` 升序（同姓名按 id 升序，保证稳定）。
  Future<List<domain.ContactEvent>> listAll() async {
    final rows = await (_db.select(_db.contactEvent)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.contactName),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 指定月日命中的纪念日，按 `day` 升序、同日按 `contact_name` 升序。
  ///
  /// 命中口径只看月日：`year` 为 null（每年重复）与指明年份的行都会返回。
  /// 日历按整月批量取数请用 [listForMonth]，**不要按格子逐日调**。
  Future<List<domain.ContactEvent>> listForMonthDay(int month, int day) async {
    _requireMonthDay(month, day);
    final rows = await (_db.select(_db.contactEvent)
          ..where(
            (t) =>
                t.deletedAt.isNull() & t.month.equals(month) & t.day.equals(day),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.day),
            (t) => OrderingTerm.asc(t.contactName),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 某个月整月命中的纪念日（供月历一次性取数）。
  Future<List<domain.ContactEvent>> listForMonth(int month) async {
    _requireMonth(month);
    final rows = await (_db.select(_db.contactEvent)
          ..where((t) => t.deletedAt.isNull() & t.month.equals(month))
          ..orderBy([
            (t) => OrderingTerm.asc(t.day),
            (t) => OrderingTerm.asc(t.contactName),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 设置提醒：两个通道开关 + 提醒时刻（当天第几分钟）。
  ///
  /// [remindMinute] 为 null = 不提醒；非 null 必须在 0..1439，否则抛
  /// [ArgumentError]。只有「值真的变了」才写库并 `rev + 1`。
  Future<void> setReminder(
    String id, {
    required bool notifyPc,
    required bool notifyMobile,
    int? remindMinute,
  }) async {
    if (remindMinute != null && (remindMinute < 0 || remindMinute > 1439)) {
      throw ArgumentError.value(
        remindMinute,
        'remindMinute',
        '必须在 0..1439（当天第几分钟）',
      );
    }
    final row = await _rowOfId(id);
    if (row == null) {
      throw StateError('纪念日不存在：$id');
    }
    final pc = notifyPc ? 1 : 0;
    final mobile = notifyMobile ? 1 : 0;
    if (row.notifyPc == pc &&
        row.notifyMobile == mobile &&
        row.remindMinute == remindMinute) {
      return;
    }

    final now = nowMillis();
    final nextRev = row.rev + 1;
    await _oplog.writeWithOplog<void>(
      table: TableNames.contactEvent,
      id: id,
      changedFields: <String, Object?>{
        'notify_pc': pc,
        'notify_mobile': mobile,
        'remind_minute': remindMinute,
        'updated_at': now,
        'rev': nextRev,
      },
      write: () => (_db.update(_db.contactEvent)..where((t) => t.id.equals(id)))
          .write(
        ContactEventCompanion(
          notifyPc: Value(pc),
          notifyMobile: Value(mobile),
          remindMinute: Value(remindMinute),
          updatedAt: Value(now),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  /// 软删一条纪念日（写墓碑），不物理删除。
  ///
  /// 幂等：id 不存在或已软删 ⇒ 直接返回，不写库（重复删除不该涨 `rev`）。
  /// 复活走 [upsertFromContact]（导入同一个人同一事件会清墓碑）。
  Future<void> softDelete(String id) async {
    final row = await _rowOfId(id);
    if (row == null || row.deletedAt != null) {
      return;
    }
    final now = nowMillis();
    final nextRev = row.rev + 1;
    await _oplog.writeWithOplog<void>(
      table: TableNames.contactEvent,
      id: id,
      changedFields: <String, Object?>{
        'deleted_at': now,
        'updated_at': now,
        'rev': nextRev,
      },
      isDelete: true,
      deletedAt: now,
      write: () => (_db.update(_db.contactEvent)..where((t) => t.id.equals(id)))
          .write(
        ContactEventCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  Future<ContactEventData?> _rowOfId(String id) {
    return (_db.select(_db.contactEvent)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<ContactEventData?> _rowOfKey(String contactKey, String eventType) {
    return (_db.select(_db.contactEvent)..where(
          (t) => t.contactKey.equals(contactKey) & t.eventType.equals(eventType),
        ))
        .getSingleOrNull();
  }

  domain.ContactEvent _toEntity(ContactEventData row) {
    return domain.ContactEvent(
      id: row.id,
      contactKey: row.contactKey,
      contactName: row.contactName,
      eventType: row.eventType,
      month: row.month,
      day: row.day,
      year: row.year,
      notifyPc: row.notifyPc != 0,
      notifyMobile: row.notifyMobile != 0,
      remindMinute: row.remindMinute,
      sourceRef: row.sourceRef,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
      originDeviceId: row.originDeviceId,
      rev: row.rev,
    );
  }
}

void _requireMonth(int month) {
  if (month < 1 || month > 12) {
    throw ArgumentError.value(month, 'month', '必须在 1..12');
  }
}

void _requireMonthDay(int month, int day) {
  _requireMonth(month);
  if (day < 1 || day > 31) {
    throw ArgumentError.value(day, 'day', '必须在 1..31');
  }
}
