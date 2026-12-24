// KAYAN VISION: one cause, one case. Things are joined only by a written map of what depends on what, together with a
// direct signal about the cause; happening at the same time is never enough.
import 'kv_core.dart';
import 'kv_engine.dart';
import 'kv_events.dart';

/// Written by a person: these devices hang on this switch, line or power circuit.
class KvLink {
  final String id, branch;
  String name;
  final Set<String> members;
  KvLink(this.id, this.branch, this.name, this.members);
  Map toJson() => {'id': id, 'branch': branch, 'name': name, 'members': [...members]};
  static KvLink of(Map j) => KvLink(j['id'], j['branch'], j['name'], (j['members'] as List).cast<String>().toSet());
}

enum KvMember { down, silent, back }

class KvIncident {
  final String id, link, branch;
  String name;
  DateTime at;
  DateTime? causeBack, closed;

  /// false: only a likely cause. It hides nothing and joins nothing until a person agrees.
  bool sure;
  int times;
  final Map<String, KvMember> members;
  final Set<String> detached;
  KvIncident(this.id, this.link, this.branch, this.name, this.at, this.sure, this.members, {this.causeBack, this.closed, this.times = 1, Set<String>? detached}) : detached = detached ?? {};
  bool get open => closed == null;
  int count(KvMember m) => members.values.where((x) => x == m).length;
  Map toJson() => {
        'id': id,
        'link': link,
        'branch': branch,
        'name': name,
        'at': at.toIso8601String(),
        'back': causeBack?.toIso8601String(),
        'closed': closed?.toIso8601String(),
        'sure': sure,
        'times': times,
        'members': {for (final e in members.entries) e.key: e.value.name},
        'detached': [...detached]
      };
  static KvIncident of(Map j) => KvIncident(j['id'], j['link'], j['branch'], j['name'], DateTime.parse(j['at']), j['sure'], {for (final e in (j['members'] as Map).entries) e.key: KvMember.values.byName(e.value)},
      causeBack: DateTime.tryParse(j['back'] ?? ''), closed: DateTime.tryParse(j['closed'] ?? ''), times: j['times'], detached: (j['detached'] as List).cast<String>().toSet());
}

/// Rules that only say "I cannot hear this device". A cold room that is too warm is never one of them.
const _deaf = {'R21', 'R23', 'R24', 'R37', 'R45', 'R46'};

KvIncident? kvParent(KvEngine g, KvCase c) => !_deaf.contains(c.rule) || c.evidence.isEmpty
    ? null
    : g.incidents.where((i) => i.open && i.sure && i.branch == c.branch && i.members.containsKey(c.evidence.first.device) && !i.detached.contains(c.evidence.first.device)).firstOrNull;

void kvIncidents(KvEngine g, String branch, List<KvEvent> events, DateTime t) {
  for (final l in g.links.where((l) => l.branch == branch)) {
    KvEvent? cause;
    final state = <String, KvEvent>{};
    for (final e in events) {
      if (e.type == 'link.state' && e.device == l.id) cause = e;
      if (e.type == 'source.state' && l.members.contains(e.device)) state[e.device] = e;
    }
    var i = g.incidents.where((i) => i.link == l.id && i.open).firstOrNull;
    final down = cause != null && cause.s('state') == 'down', sure = down && cause.b('confirmed') && cause.health_ == KvHealth.good;
    if (i == null) {
      final lost = [for (final e in state.values) if (e.s('state') != 'good') e.at]..sort();
      // no word from the cause itself, yet most of its devices fell silent within a minute: a likely cause, said as such
      final likely = !down && lost.length >= 3 && lost.length * 2 > l.members.length && lost.last.difference(lost.first) <= const Duration(minutes: 1);
      if (!down && !likely) continue;
      final before = g.incidents.where((x) => x.link == l.id && x.closed != null && t.difference(x.closed!) < const Duration(hours: 1)).lastOrNull;
      if (before != null) {
        i = before
          ..closed = null
          ..causeBack = null
          ..sure = sure
          ..times += 1;
      } else {
        i = KvIncident(kvId('i'), l.id, branch, l.name, down ? cause.at : lost.first, sure, {});
        g.incidents.add(i);
      }
      g.gate.audit.add('system', 'incident.open', i.id);
    }
    if (sure && !i.sure) i.sure = true;
    i.causeBack = cause != null && !down && !cause.at.isBefore(i.at) ? cause.at : null;
    for (final m in l.members) {
      final e = state[m];
      final good = e != null && e.s('state') == 'good' && !e.at.isBefore(i.at);
      // a device that has not spoken since the start is not called healthy
      i.members[m] = good ? KvMember.back : (e != null && e.s('state') != 'good' ? KvMember.down : KvMember.silent);
    }
    if (i.sure) {
      for (final c in g.cases.where((c) => c.branch == branch && c.open && c.parent == null)) {
        c.parent = kvParent(g, c)?.id;
        if (c.parent != null) g.notices.cancel({c.id});
      }
    }
    final all = i.members.values.every((m) => m == KvMember.back);
    if (all && (i.causeBack != null || !i.sure)) {
      i.closed = t;
      g.gate.audit.add('system', 'incident.close', i.id);
    }
  }
}

/// The reviewer says: this one has its own fault.
void kvDetach(KvEngine g, KvSession s, KvIncident i, String device) {
  g.gate.need(s, KvPerm.review, branch: i.branch);
  i.detached.add(device);
  for (final c in g.cases.where((c) => c.parent == i.id && c.evidence.isNotEmpty && c.evidence.first.device == device)) {
    c.parent = null;
  }
  g.gate.audit.add(s.user, 'incident.detach', i.id);
}
