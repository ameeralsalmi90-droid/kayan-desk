// KAYAN VISION: keeps the events, asks the rules, and turns the answers into cases and tasks.
import 'dart:convert';

import 'kv_core.dart';
import 'kv_events.dart';
import 'kv_incident.dart';
import 'kv_notify.dart';
import 'kv_rules.dart';

enum KvMode { test, alert, task }

enum KvPriority { low, normal, high, critical }

/// What the list shows beside a rule.
enum KvRuleState { off, test, alert, task, needsPermit, weakSource }

/// A season with its own hours (Ramadan, holidays).
class KvSeason {
  final DateTime from, until;
  final int fromHour, toHour;
  const KvSeason(this.from, this.until, this.fromHour, this.toHour);
  List toJson() => [from.toIso8601String(), until.toIso8601String(), fromHour, toHour];
  static KvSeason of(List l) => KvSeason(DateTime.parse(l[0]), DateTime.parse(l[1]), l[2], l[3]);
}

class KvRuleSetting {
  bool on;
  KvMode mode;
  final Map<String, num> params;
  final Set<String> excusesOff;
  Set<String>? branches, zones;
  int fromHour, toHour; // local working window of the rule; 0..24 = always
  KvPriority priority;
  String owner, escalateTo;
  int escalate, repeat; // minutes
  final List<KvSeason> seasons;
  KvRuleSetting(
      {this.on = false,
      this.mode = KvMode.alert,
      Map<String, num>? params,
      Set<String>? excusesOff,
      this.branches,
      this.zones,
      this.fromHour = 0,
      this.toHour = 24,
      this.priority = KvPriority.normal,
      this.owner = '',
      this.escalateTo = '',
      List<KvSeason>? seasons,
      this.escalate = 30,
      this.repeat = 30})
      : seasons = seasons ?? [],
        params = params ?? {},
        excusesOff = excusesOff ?? {};

  num p(KvRule r, String k) => params[k] ?? r.params.firstWhere((x) => x.key == k).def;

  bool inHours(DateTime t) {
    final h = t.toLocal().hour;
    final s = seasons.where((s) => !t.isBefore(s.from) && t.isBefore(s.until)).firstOrNull;
    final a = s?.fromHour ?? fromHour, b = s?.toHour ?? toHour;
    return a <= b ? h >= a && h < b : h >= a || h < b;
  }

  Map<String, Object?> toJson() => {
        'on': on,
        'mode': mode.name,
        'params': params,
        'excusesOff': [...excusesOff],
        'branches': branches?.toList(),
        'zones': zones?.toList(),
        'fromHour': fromHour,
        'toHour': toHour,
        'priority': priority.name,
        'owner': owner,
        'escalate': escalate,
        'escalateTo': escalateTo,
        'seasons': [for (final s in seasons) s.toJson()],
        'repeat': repeat
      };
  static KvRuleSetting of(Map j) => KvRuleSetting(
      on: j['on'] == true,
      mode: KvMode.values.byName(j['mode']),
      params: Map<String, num>.from(j['params']),
      excusesOff: (j['excusesOff'] as List).cast<String>().toSet(),
      branches: (j['branches'] as List?)?.cast<String>().toSet(),
      zones: (j['zones'] as List?)?.cast<String>().toSet(),
      fromHour: j['fromHour'],
      toHour: j['toHour'],
      priority: KvPriority.values.byName(j['priority']),
      owner: j['owner'],
      escalate: j['escalate'],
      escalateTo: j['escalateTo'] ?? '',
      seasons: [for (final s in j['seasons'] ?? []) KvSeason.of(s)],
      repeat: j['repeat']);
  KvRuleSetting copy() => of(jsonDecode(jsonEncode(toJson())));
}

class KvRuleChange {
  final DateTime at;
  final String who, code, why;
  final Map before, after;
  final int openCases;
  KvRuleChange(this.at, this.who, this.code, this.why, this.before, this.after, this.openCases);
  Map toJson() => {'at': at.toIso8601String(), 'who': who, 'code': code, 'why': why, 'before': before, 'after': after, 'open': openCases};
  static KvRuleChange of(Map j) => KvRuleChange(DateTime.parse(j['at']), j['who'], j['code'], j['why'], j['before'], j['after'], j['open']);
}

/// A second copy of a rule for one place, written by hand or from an Arabic sentence. The shared rule stays as it is.
enum KvStage { draft, silent, pending, active, stopped }

class KvVariant {
  final String id, code;
  String title;
  int revision;
  KvStage stage;
  KvRuleSetting setting;
  String approvedBy;
  DateTime? approvedAt;
  final List<Map> history;
  KvVariant(this.id, this.code, this.title, this.setting, {this.revision = 1, this.stage = KvStage.draft, this.approvedBy = '', this.approvedAt, List<Map>? history}) : history = history ?? [];
  bool get runs => stage == KvStage.active || stage == KvStage.silent;
  Map toJson() => {
        'id': id,
        'code': code,
        'title': title,
        'revision': revision,
        'stage': stage.name,
        'setting': setting.toJson(),
        'by': approvedBy,
        'at': approvedAt?.toIso8601String(),
        'history': history
      };
  static KvVariant of(Map j) => KvVariant(j['id'], j['code'], j['title'], KvRuleSetting.of(j['setting']),
      revision: j['revision'], stage: KvStage.values.byName(j['stage']), approvedBy: j['by'], approvedAt: DateTime.tryParse(j['at'] ?? ''), history: (j['history'] as List).cast<Map>());
}

enum KvStatus { fresh, reviewing, justified, needsAction, unknown, closed }

class KvStep {
  final DateTime at;
  final String who, ar, en;
  final KvStatus status;
  KvStep(this.at, this.who, this.status, this.ar, this.en);
  Map toJson() => {'at': at.toIso8601String(), 'who': who, 'status': status.name, 'ar': ar, 'en': en};
  static KvStep of(Map j) => KvStep(DateTime.parse(j['at']), j['who'], KvStatus.values.byName(j['status']), j['ar'], j['en']);
}

class KvCase {
  final String id, key, rule, branch, zone;
  final DateTime at; // when the thing itself happened
  final DateTime opened;
  KvPriority priority;
  bool silent, escalated, muted;
  KvVerdict verdict;
  KvStatus status;
  String ar, en, missing;
  List<KvEvent> evidence;
  final List<KvStep> steps;
  String? task, parent; // parent: the shared cause it belongs to
  int revision; // of the rule that opened it
  bool late;
  KvCase(this.id, this.key, this.rule, this.branch, this.zone, this.at, this.opened, this.priority, this.verdict, this.status, this.ar, this.en, this.missing, this.evidence,
      {List<KvStep>? steps, this.silent = false, this.escalated = false, this.muted = false, this.task, this.parent, this.revision = 0, this.late = false})
      : steps = steps ?? [];
  bool get open => status != KvStatus.closed && status != KvStatus.justified;
  bool get byHand => steps.any((s) => s.who != 'system');

  Map toJson() => {
        'id': id,
        'key': key,
        'rule': rule,
        'branch': branch,
        'zone': zone,
        'at': at.toIso8601String(),
        'opened': opened.toIso8601String(),
        'priority': priority.name,
        'verdict': verdict.name,
        'status': status.name,
        'ar': ar,
        'en': en,
        'missing': missing,
        'evidence': [for (final e in evidence) e.toJson()],
        'steps': [for (final s in steps) s.toJson()],
        'silent': silent,
        'escalated': escalated,
        'muted': muted,
        'task': task,
        'parent': parent,
        'revision': revision,
        'late': late
      };
  static KvCase of(Map j) => KvCase(j['id'], j['key'], j['rule'], j['branch'], j['zone'], DateTime.parse(j['at']), DateTime.parse(j['opened']), KvPriority.values.byName(j['priority']),
      KvVerdict.values.byName(j['verdict']), KvStatus.values.byName(j['status']), j['ar'], j['en'], j['missing'], [for (final e in j['evidence']) KvEvent.parse(e, DateTime.parse(e['received_at_utc']))],
      steps: [for (final s in j['steps']) KvStep.of(s)], silent: j['silent'] == true, escalated: j['escalated'] == true, muted: j['muted'] == true, task: j['task'], parent: j['parent'], revision: j['revision'] ?? 0, late: j['late'] == true);
}

/// The little that leaves the module: a kind of work and where. No picture, no person, no amount, no camera address.
class KvTask {
  static const schema = 'kayan.vision.task/1';
  final String id, caseRef, kind, branch, zone, ar, en, owner;
  final DateTime made, due;
  final KvPriority priority;
  final String escalateTo;
  bool done;
  DateTime? doneAt;
  String proof; // e.g. a scanned barcode
  KvTask(this.id, this.caseRef, this.kind, this.branch, this.zone, this.ar, this.en, this.owner, this.made, this.due, this.priority, {this.done = false, this.doneAt, this.proof = '', this.escalateTo = ''});
  Map<String, Object?> toJson() => {
        'schema': schema,
        'task_id': id,
        'case_ref': caseRef,
        'kind': kind,
        'branch_ref': branch,
        'zone_ref': zone,
        'title_ar': ar,
        'title_en': en,
        'owner_role': owner,
        'created_at_utc': made.toUtc().toIso8601String(),
        'due_at_utc': due.toUtc().toIso8601String(),
        'priority': priority.name,
        'escalate_to_role': escalateTo,
        'done': done,
        'done_at_utc': doneAt?.toUtc().toIso8601String(),
        'proof': proof
      };
  static KvTask of(Map j) => KvTask(j['task_id'], j['case_ref'], j['kind'], j['branch_ref'], j['zone_ref'], j['title_ar'], j['title_en'], j['owner_role'], DateTime.parse(j['created_at_utc']),
      DateTime.parse(j['due_at_utc']), KvPriority.values.byName(j['priority']),
      done: j['done'], doneAt: DateTime.tryParse(j['done_at_utc'] ?? ''), proof: j['proof'], escalateTo: j['escalate_to_role'] ?? '');
}

/// Where tasks go. The local list is the only one switched on; KAYAN CONNECT and INVENTORY MOBILE get the same form.
abstract class KvTaskConnector {
  String get name;
  void send(KvTask t);
}

class KvLocalTasks implements KvTaskConnector {
  final tasks = <KvTask>[];
  @override
  String get name => 'local';
  @override
  void send(KvTask t) => tasks.add(t);
}

class KvBranch {
  final String id;
  String name;
  final bool lab;
  KvBranch(this.id, this.name, {this.lab = false});
}

class KvEngine {
  final KvGate gate;
  final DateTime Function() now;
  final List<KvTaskConnector> connectors;
  final KvLocalTasks local;
  final settings = <String, KvRuleSetting>{for (final r in kvRules) r.code: KvRuleSetting()};
  final changes = <KvRuleChange>[];
  final branches = <String, KvBranch>{};
  final cases = <KvCase>[];
  final variants = <KvVariant>[];
  final links = <KvLink>[];
  final incidents = <KvIncident>[];
  late final notices = KvNotifier(now);

  /// Same key, different words: neither replaces the other; someone has to look.
  final conflicts = <(KvEvent, KvEvent)>[];
  int dropped = 0;
  final int most;
  final _events = <String, List<KvEvent>>{};
  final _seen = <String, KvEvent>{};
  final _seq = <String, (int, DateTime?)>{}; // last in order, gap since
  final _late = <String, Set<int>>{};

  /// a new alert the user should hear about
  void Function(KvCase c)? onAlert;

  /// Facts older than this when they arrive are kept and judged, but nobody is woken up for them.
  static const lateAfter = Duration(hours: 1);
  static const keep = Duration(hours: 48);

  KvEngine(this.gate, {DateTime Function()? now, List<KvTaskConnector>? connectors, KvLocalTasks? local, this.most = 20000})
      : now = now ?? DateTime.now,
        local = local ?? KvLocalTasks(),
        connectors = connectors ?? [];

  List<KvEvent> events(String branch) => List.unmodifiable(_events[branch] ?? const []);

  // ---- events in

  /// Returns false for a repeat. Throws [KvRefused] when this material may not be used at all.
  bool add(KvEvent e) {
    final b = branches[e.branch];
    if (b == null) throw const KvRefused('branch', 'فرع غير معروف', 'Unknown branch');
    // a drawn or invented fact never enters a real branch, and a real one never enters the laboratory
    if ((e.kind == KvSourceKind.lab || e.signal == KvSignal.simulated) && !b.lab) throw const KvRefused('lab', 'حدث تجريبي على فرع حقيقي', 'A laboratory event for a real branch');
    if (!b.lab && !KvEvent.health.contains(e.type)) {
      if (KvEvent.people.contains(e.type) && !gate.permitted(KvUse.visualPeople, e.branch, lab: false) ||
          e.visual && !KvEvent.people.contains(e.type) && !gate.permitted(KvUse.visualObjects, e.branch, lab: false)) {
        gate.audit.add('system', 'refused.permit.${e.type}', e.branch);
        throw const KvRefused('permit', 'يحتاج موافقة نظامية موثقة وسارية لهذا الفرع', 'Needs a documented permit that is valid for this branch');
      }
    }
    final k = '${e.branch}|${e.kind.name}|${e.id}', old = _seen[k];
    if (old != null && old.revision == e.revision && !kvSame(old, e)) {
      if (!conflicts.any((c) => c.$1.id == e.id && kvSame(c.$2, e))) conflicts.add((old, e));
      return false;
    }
    if (old != null && old.revision >= e.revision) return false;
    final l = _events[e.branch] ??= [];
    if (old != null) l.remove(old);
    _seen.remove(k);
    _seen[k] = e;
    while (_seen.length > most * 4) {
      _seen.remove(_seen.keys.first);
    }
    var i = l.length;
    while (i > 0 && l[i - 1].at.isAfter(e.at)) {
      i--;
    }
    l.insert(i, e);
    if (l.length > most) {
      final o = l.removeAt(0); // its key stays known, so a repeat is still a repeat
      // what was dropped is said openly, once an hour
      if (dropped++ == 0 || now().difference(_lastDrop!) > const Duration(hours: 1)) {
        _lastDrop = now();
        gate.audit.add('system', 'queue.full', e.branch);
        _gapFrom[e.branch] = o.at;
      }
    }
    if (e.sequence > 0) _order(e);
    return true;
  }

  DateTime? _lastDrop;
  final _gapFrom = <String, DateTime>{};

  /// From this time back the memory of the branch is incomplete.
  DateTime? coverageFrom(String branch) => _gapFrom[branch];

  /// A missing number means missing facts: said openly after two minutes, and taken back when the late ones arrive.
  void _order(KvEvent e) {
    final k = '${e.branch}|${e.kind.name}|${e.device}';
    final s = _seq[k];
    if (s == null) {
      _seq[k] = (e.sequence, null);
      return;
    }
    final wait = _late[k] ??= {};
    if (e.sequence > s.$1) wait.add(e.sequence);
    var n = s.$1;
    while (wait.remove(n + 1)) {
      n++;
    }
    if (wait.isEmpty && s.$2 != null) _health(e, 'good');
    _seq[k] = (n, wait.isEmpty ? null : s.$2 ?? now());
  }

  void _health(KvEvent e, String state) => add(KvEvent(
      id: kvId('gap'), kind: KvSourceKind.system, branch: e.branch, device: '${e.kind.name}:${e.device}', type: 'clock.state', at: now(), signal: KvSignal.record, data: {'state': state, 'skew_ms': 0}));

  // ---- rules

  KvRuleState stateOf(String code, {String? branch}) {
    final s = settings[code]!, r = kvRuleOf[code]!;
    if (!s.on) return KvRuleState.off;
    final b = branch == null ? branches.values : [if (branches[branch] != null) branches[branch]!];
    if (b.isNotEmpty && b.every((b) => !_permit(r, b))) return KvRuleState.needsPermit;
    if (b.isNotEmpty && r.needs != KvNeeds.health && b.every((b) => _weak(r, b.id))) return KvRuleState.weakSource;
    return switch (s.mode) { KvMode.test => KvRuleState.test, KvMode.alert => KvRuleState.alert, KvMode.task => KvRuleState.task };
  }

  bool permit(KvRule r, KvBranch b) => _permit(r, b);
  bool _permit(KvRule r, KvBranch b) => switch (r.needs) {
        KvNeeds.objects => gate.permitted(KvUse.visualObjects, b.id, lab: b.lab),
        KvNeeds.people => gate.permitted(KvUse.visualPeople, b.id, lab: b.lab),
        KvNeeds.both => gate.permitted(KvUse.visualPeople, b.id, lab: b.lab) && gate.permitted(KvUse.posLink, b.id, lab: b.lab),
        _ => true,
      };

  /// Every camera of the branch is out: rules that look cannot say anything.
  bool _weak(KvRule r, String branch) {
    if (r.needs == KvNeeds.sales || r.needs == KvNeeds.sensors) return false;
    final last = <String, KvEvent>{};
    for (final e in _events[branch] ?? const <KvEvent>[]) {
      if (e.type == 'source.state' || e.type == 'view.state') last['${e.type}|${e.device}'] = e;
    }
    final d = {for (final e in last.values) e.device};
    return d.isNotEmpty && d.every((x) => last.entries.any((e) => e.key.endsWith('|$x') && e.value.s('state') != 'good'));
  }

  void change(KvSession s, String code, KvRuleSetting next, String why) {
    gate.need(s, KvPerm.rules);
    final r = kvRuleOf[code]!;
    for (final p in r.params) {
      final v = next.params[p.key];
      if (v != null && (v < p.min || v > p.max)) throw KvRefused('value', 'القيمة خارج الحدود: ${p.ar}', 'Out of range: ${p.en}');
    }
    final before = settings[code]!.toJson(), open = cases.where((c) => c.rule == code && c.open).length;
    settings[code] = next;
    changes.add(KvRuleChange(now(), s.user, code, why, before, next.toJson(), open));
    gate.audit.add(s.user, 'rule.change', code);
    if (!next.on) notices.cancel({for (final c in cases.where((c) => c.rule == code && !c.key.startsWith('v-'))) c.id});
  }

  void stage(KvSession s, KvVariant v, KvStage to) {
    gate.need(s, to == KvStage.active ? KvPerm.approve : KvPerm.rules);
    const next = {
      KvStage.draft: {KvStage.silent, KvStage.stopped},
      KvStage.silent: {KvStage.pending, KvStage.draft, KvStage.stopped},
      KvStage.pending: {KvStage.active, KvStage.draft, KvStage.stopped},
      KvStage.active: {KvStage.stopped, KvStage.silent},
      KvStage.stopped: {KvStage.draft},
    };
    if (!next[v.stage]!.contains(to)) throw const KvRefused('stage', 'تُختبر القاعدة بصمت ثم تُعتمد قبل التفعيل', 'A rule is tested silently and approved before it is switched on');
    v.stage = to;
    v.history.add({'at': now().toIso8601String(), 'who': s.user, 'stage': to.name, 'revision': v.revision});
    if (to == KvStage.active) {
      v
        ..approvedBy = s.user
        ..approvedAt = now();
    }
    if (to == KvStage.stopped) notices.cancel({for (final c in cases.where((c) => c.key.startsWith('${v.id}|'))) c.id});
    gate.audit.add(s.user, 'variant.${to.name}', '${v.id}/${v.revision}');
  }

  /// New words for a rule are a new revision and go through the tests again. Old cases keep the revision that opened them.
  void revise(KvSession s, KvVariant v, KvRuleSetting next, String why) {
    gate.need(s, KvPerm.rules);
    v.history.add({'at': now().toIso8601String(), 'who': s.user, 'why': why, 'revision': v.revision, 'setting': v.setting.toJson()});
    v
      ..setting = next
      ..revision = v.revision + 1
      ..stage = KvStage.draft
      ..approvedBy = ''
      ..approvedAt = null;
    notices.cancel({for (final c in cases.where((c) => c.key.startsWith('${v.id}|'))) c.id});
    gate.audit.add(s.user, 'variant.revise', '${v.id}/${v.revision}');
  }

  void restore(KvSession s, KvVariant v, int revision) =>
      revise(s, v, KvRuleSetting.of(v.history.lastWhere((h) => h['revision'] == revision && h['setting'] != null)['setting']), 'restore $revision');

  KvRuleView view(String code, String branch, List<KvEvent> events, DateTime at, [KvRuleSetting? with_]) {
    final r = kvRuleOf[code]!, s = with_ ?? settings[code]!;
    return KvRuleView(branch, events, at.toUtc(), (k) => s.p(r, k), (t) => !s.excusesOff.contains(t));
  }

  /// Ask every rule that is on. Called after events and every few seconds, because time alone also changes answers.
  void run() {
    final t = now();
    _seq.updateAll((k, v) {
      if (v.$2 == null || t.difference(v.$2!) < const Duration(minutes: 2)) return v;
      final e = _events[k.split('|').first]?.where((e) => '${e.branch}|${e.kind.name}|${e.device}' == k).lastOrNull;
      if (e != null) _pendingGap.add(e);
      return (v.$1 == 0 ? 0 : (_late[k]!..clear()).isEmpty ? _seenMax(k) : v.$1, null);
    });
    for (final e in List.of(_pendingGap)) {
      _health(e, 'gap');
    }
    _pendingGap.clear();
    for (final b in branches.values) {
      final l = _events[b.id];
      if (l == null) continue;
      while (l.isNotEmpty && t.difference(l.first.at) > keep) {
        final e = l.removeAt(0);
        _seen.remove('${e.branch}|${e.kind.name}|${e.id}');
      }
      // a source whose clock runs ahead does not decide anything before its time comes
      var known = l.length;
      while (known > 0 && l[known - 1].at.isAfter(t)) {
        known--;
      }
      final seen = known == l.length ? l : l.sublist(0, known);
      kvIncidents(this, b.id, seen, t);
      for (final r in kvRules) {
        if (!_permit(r, b)) continue;
        final own = [for (final v in variants) if (v.code == r.code && v.runs) v];
        final taken = {for (final v in own) if (v.stage == KvStage.active) ...?v.setting.zones};
        for (final (id, s, rev) in [for (final v in own) (v.id, v.stage == KvStage.silent ? (v.setting.copy()..mode = KvMode.test) : v.setting, v.revision), (r.code, settings[r.code]!, changes.length)]) {
          final base = id == r.code;
          if (base && !s.on || s.branches != null && !s.branches!.contains(b.id)) continue;
          final found = [
            for (final f in r.ask(view(r.code, b.id, seen, t, s)))
              // a place with its own version of the rule is not judged twice
              if ((s.zones == null || s.zones!.contains(f.zone)) && !(base && taken.contains(f.zone)) && s.inHours(f.at)) f
          ];
          _match(r, s, b.id, found, t, id, rev);
        }
      }
    }
    notices.tick(this);
    for (final k in local.tasks.where((k) => !k.done && t.isAfter(k.due))) {
      final c = cases.where((c) => c.id == k.caseRef).firstOrNull;
      if (c == null || c.escalated || !c.open) continue;
      c.escalated = true;
      final to = k.escalateTo;
      _step(c, 'system', c.status, to.isEmpty ? 'تجاوزت المهمة مهلتها: رُفعت إلى مدير الفرع' : 'تجاوزت المهمة مهلتها: رُفعت إلى $to', to.isEmpty ? 'The task is overdue: raised to the branch manager' : 'The task is overdue: raised to $to');
      _tell(c, escalated: true);
    }
  }

  void _tell(KvCase c, {bool escalated = false}) {
    if (c.silent || c.muted || c.parent != null || c.late && !escalated) return;
    if (notices.raise(this, c, escalated: escalated)) onAlert?.call(c);
  }

  final _pendingGap = <KvEvent>[];
  int _seenMax(String k) => _seen.values.where((e) => '${e.branch}|${e.kind.name}|${e.device}' == k).fold(0, (a, e) => e.sequence > a ? e.sequence : a);

  void _match(KvRule r, KvRuleSetting s, String branch, List<KvFinding> found, DateTime t, String id, int revision) {
    final live = <String>{};
    for (final f in found) {
      final key = '$id|$branch|${f.key}';
      live.add(key);
      final mine = cases.where((c) => c.key == key).toList();
      final same = mine.where((c) => c.open || !f.at.isAfter(c.at)).lastOrNull;
      if (same != null) {
        if (same.open) _update(same, f, r, s, t);
        continue; // decided before: a late repeat does not open it again
      }
      final near = mine.lastOrNull;
      if (near != null && t.difference(near.steps.last.at) < Duration(minutes: s.repeat)) {
        // it came straight back: the same case goes on, nobody is asked twice
        near
          ..evidence = f.evidence
          ..verdict = f.verdict;
        _step(near, 'system', _first(f.verdict), 'عادت الحالة خلال مدة التكرار', 'It came back within the repeat time');
        _task(near, r, s, t);
        continue;
      }
      final c = KvCase(kvId('c'), key, r.code, branch, f.zone, f.at, t, s.priority, f.verdict, _first(f.verdict), f.ar, f.en, f.missing, f.evidence, silent: s.mode == KvMode.test, revision: revision, late: f.evidence.any((e) => e.received.difference(e.at) > lateAfter));
      _step(c, 'system', c.status, f.ar, f.en);
      c.parent = kvParent(this, c)?.id;
      cases.add(c);
      _task(c, r, s, t);
      _tell(c);
    }
    for (final c in cases.where((c) => c.key.startsWith('$id|$branch|') && c.open && !live.contains(c.key))) {
      if (t.difference(c.at) > keep - const Duration(hours: 1)) continue; // the events are leaving memory; a person decides
      final k = local.tasks.where((k) => k.id == c.task).firstOrNull;
      if (k != null) {
        _step(c, 'system', KvStatus.closed, k.done ? 'أُنجزت المهمة وتحقق المصدر من زوال السبب' : 'زال السبب وتحقق المصدر قبل تأكيد المهمة',
            k.done ? 'The task is done and the source confirmed it' : 'The cause is gone and the source confirmed it');
        k.done = true;
      } else if (c.parent != null || c.verdict == KvVerdict.action) {
        _step(c, 'system', KvStatus.closed, 'زال السبب وتحقق المصدر', 'The cause is gone and the source confirmed it');
      } else {
        _step(c, 'system', KvStatus.justified, 'وصلت بيانات تفسر الحالة', 'Records arrived that explain it');
      }
      notices.cancel({c.id});
    }
  }

  static KvStatus _first(KvVerdict v) => switch (v) { KvVerdict.action => KvStatus.needsAction, KvVerdict.review => KvStatus.fresh, KvVerdict.unknown => KvStatus.unknown };

  void _update(KvCase c, KvFinding f, KvRule r, KvRuleSetting s, DateTime t) {
    if (c.verdict == f.verdict && c.ar == f.ar && c.evidence.length == f.evidence.length) return;
    final other = c.verdict != f.verdict;
    c
      ..verdict = f.verdict
      ..ar = f.ar
      ..en = f.en
      ..missing = f.missing
      ..evidence = f.evidence;
    if (other && !c.byHand && c.task == null && f.verdict == KvVerdict.action) _tell(c);
    if (other) _step(c, 'system', c.byHand || c.task != null ? c.status : _first(f.verdict), f.ar, f.en);
    _task(c, r, s, t);
  }

  void _task(KvCase c, KvRule r, KvRuleSetting s, DateTime t) {
    if (r.task.isEmpty || s.mode != KvMode.task || c.verdict != KvVerdict.action || c.silent || c.parent != null) return;
    if (local.tasks.any((k) => k.id == c.task && !k.done)) return;
    // two rules, one empty shelf: one task
    final same = local.tasks.where((k) => !k.done && k.kind == r.task && k.branch == c.branch && k.zone == c.zone && c.zone.isNotEmpty).firstOrNull;
    if (same != null) {
      c.task = same.id;
      _step(c, 'system', c.status, 'رُبطت بمهمة قائمة للمكان نفسه', 'Joined to the open task of the same place');
      return;
    }
    final k = KvTask(kvId('t'), c.id, r.task, c.branch, c.zone, r.doAr, r.doEn, s.owner, t, t.add(Duration(minutes: s.escalate)), s.priority, escalateTo: s.escalateTo);
    c.task = k.id;
    local.send(k);
    for (final x in connectors) {
      x.send(k);
    }
    _step(c, 'system', c.status, 'أُنشئت مهمة: ${r.doAr}', 'Task made: ${r.doEn}');
  }

  void _step(KvCase c, String who, KvStatus s, String ar, String en) {
    c.status = s;
    c.steps.add(KvStep(now(), who, s, ar, en));
  }

  // ---- people

  KvCase open(KvSession s, String id) {
    final c = cases.where((c) => c.id == id).firstOrNull;
    // the same answer for "not there" and "not yours"
    if (c == null || !gate.may(s, KvPerm.review, branch: c.branch)) {
      gate.audit.add(s.user, 'refused.case', '');
      throw const KvRefused('permission', 'الحالة غير متاحة لك', 'This case is not available to you');
    }
    return c;
  }

  Iterable<KvCase> casesFor(KvSession s) => cases.where((c) => gate.may(s, KvPerm.review, branch: c.branch));

  void decide(KvSession s, String id, KvStatus to, String why) {
    final c = open(s, id);
    if (why.trim().isEmpty && to != KvStatus.reviewing) throw const KvRefused('reason', 'اكتب السبب', 'Write the reason');
    _step(c, s.user, to, why, why);
    notices.ackCase(c.id, s.user);
    gate.audit.add(s.user, 'case.${to.name}', c.id);
  }

  void mute(KvSession s, String id, bool v) => open(s, id).muted = v;

  /// A person hands the work out: the same task a rule would make, once per place, whatever the rule may do by itself.
  KvTask assign(KvSession s, String id) {
    final c = open(s, id), r = kvRuleOf[c.rule]!, st = settings[c.rule]!, t = now();
    gate.need(s, KvPerm.tasks, branch: c.branch);
    if (r.task.isEmpty) throw const KvRefused('task', 'هذه القاعدة لا تنشئ مهمة', 'This rule makes no task');
    if (!c.open) throw const KvRefused('task', 'الحالة مغلقة', 'The case is closed');
    final old = local.tasks.where((k) => !k.done && (k.id == c.task || k.kind == r.task && k.branch == c.branch && k.zone == c.zone && c.zone.isNotEmpty)).firstOrNull;
    if (old != null) {
      c.task = old.id;
      return old;
    }
    final k = KvTask(kvId('t'), c.id, r.task, c.branch, c.zone, r.doAr, r.doEn, st.owner, t, t.add(Duration(minutes: st.escalate)), c.priority, escalateTo: st.escalateTo);
    c.task = k.id;
    local.send(k);
    for (final x in connectors) {
      x.send(k);
    }
    notices.ackCase(c.id, s.user);
    _step(c, s.user, KvStatus.needsAction, 'كلّف بالمهمة: ${r.doAr}', 'Assigned: ${r.doEn}');
    gate.audit.add(s.user, 'task.assign', c.id);
    return k;
  }

  /// The worker says it is done. The case closes only when the source shows it.
  void finish(KvSession s, String task, String proof) {
    final k = local.tasks.firstWhere((k) => k.id == task);
    gate.need(s, KvPerm.tasks, branch: k.branch);
    k
      ..done = true
      ..doneAt = now()
      ..proof = proof;
    final c = cases.where((c) => c.id == k.caseRef).firstOrNull;
    if (c != null) notices.ackCase(c.id, s.user);
    if (c != null && c.open) _step(c, s.user, KvStatus.reviewing, 'أُنجزت المهمة وبانتظار تحقق المصدر', 'Task done, waiting for the source to confirm');
  }

  String link(KvCase c) => 'kayan-vision:case/${c.id}';

  Map save() => {
        'settings': {for (final e in settings.entries) e.key: e.value.toJson()},
        'changes': [for (final c in changes) c.toJson()],
        'cases': [for (final c in cases) c.toJson()],
        'tasks': [for (final k in local.tasks) k.toJson()],
        'variants': [for (final v in variants) v.toJson()],
        'links': [for (final l in links) l.toJson()],
        'incidents': [for (final i in incidents) i.toJson()],
        'notices': notices.toJson(),
        'events': [for (final l in _events.values) for (final e in l) e.toJson()],
        'gapFrom': {for (final e in _gapFrom.entries) e.key: e.value.toIso8601String()},
      };
  void load(Map j) {
    (j['settings'] as Map? ?? {}).forEach((k, v) {
      if (settings.containsKey(k)) settings[k] = KvRuleSetting.of(v);
    });
    changes.addAll([for (final c in j['changes'] ?? []) KvRuleChange.of(c)]);
    cases.addAll([for (final c in j['cases'] ?? []) KvCase.of(c)]);
    local.tasks.addAll([for (final k in j['tasks'] ?? []) KvTask.of(k)]);
    variants.addAll([for (final v in j['variants'] ?? []) KvVariant.of(v)]);
    links.addAll([for (final l in j['links'] ?? []) KvLink.of(l)]);
    incidents.addAll([for (final i in j['incidents'] ?? []) KvIncident.of(i)]);
    if (j['notices'] != null) notices.load(j['notices']);
    for (final e in j['events'] ?? []) {
      try {
        final x = KvEvent.parse(e, DateTime.parse(e['received_at_utc']));
        final k = '${x.branch}|${x.kind.name}|${x.id}';
        if (now().difference(x.at) > keep || _seen.containsKey(k)) continue;
        _seen[k] = x;
        (_events[x.branch] ??= []).add(x);
        if (x.sequence > 0) {
          final q = '${x.branch}|${x.kind.name}|${x.device}', o = _seq[q];
          if (o == null || x.sequence > o.$1) _seq[q] = (x.sequence, null);
        }
      } on FormatException {
        continue;
      }
    }
    (j['gapFrom'] as Map? ?? {}).forEach((k, v) => _gapFrom[k] = DateTime.parse(v));
  }
}
