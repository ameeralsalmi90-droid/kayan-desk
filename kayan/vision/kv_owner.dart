// KAYAN VISION: the owner's page: which branch needs somebody first, saved arrangements, and the emergency view.
import 'kv_core.dart';
import 'kv_engine.dart';

class KvBranchNeed {
  final KvBranch branch;
  final int open, urgent, late, unknown;
  final Duration oldest;
  final bool offline, partial;
  final double score;
  const KvBranchNeed(this.branch, this.open, this.urgent, this.late, this.unknown, this.oldest, this.offline, this.partial, this.score);
}

/// Branches this user may see, the neediest first; a branch we cannot hear stands in its own group and is never "fine".
List<KvBranchNeed> kvNeeds(KvEngine g, KvSession s) {
  final t = g.now(), out = <KvBranchNeed>[];
  for (final b in g.branches.values) {
    if (!g.gate.may(s, KvPerm.review, branch: b.id)) continue;
    final c = [for (final c in g.cases) if (c.branch == b.id && c.open && !c.silent && c.parent == null) c];
    final inc = g.incidents.where((i) => i.branch == b.id && i.open).length;
    final late = g.local.tasks.where((k) => k.branch == b.id && !k.done && t.isAfter(k.due)).length;
    final urgent = c.where((c) => c.priority.index >= KvPriority.high.index).length + inc;
    final unknown = c.where((c) => c.status == KvStatus.unknown).length;
    final age = c.isEmpty ? Duration.zero : t.difference(c.map((c) => c.at).reduce((a, b) => a.isBefore(b) ? a : b));
    final ev = g.events(b.id);
    final offline = ev.isEmpty || t.difference(ev.last.received) > const Duration(minutes: 30);
    var score = late * 6.0 + inc * 10 + unknown + (age.inMinutes / 60).clamp(0, 12);
    for (final x in c) {
      score += const [1, 2, 5, 12][x.priority.index];
    }
    out.add(KvBranchNeed(b, c.length + inc, urgent, late, unknown, age, offline, g.coverageFrom(b.id) != null, score));
  }
  return out..sort((a, b) => a.offline != b.offline ? (a.offline ? 1 : -1) : b.score.compareTo(a.score));
}

enum KvTileKind { camera, screen, sales, stock, alerts, health }

/// Only references: no picture, no address, no secret is kept in a layout.
class KvTile {
  final KvTileKind kind;
  final String ref, branch;
  const KvTile(this.kind, this.ref, this.branch);
  Map toJson() => {'kind': kind.name, 'ref': ref, 'branch': branch};
  static KvTile of(Map j) => KvTile(KvTileKind.values.byName(j['kind']), j['ref'], j['branch']);
}

class KvLayout {
  final String id;
  String name;
  int size;
  final List<KvTile> tiles;
  KvLayout(this.id, this.name, this.tiles, {this.size = 4});
  Map toJson() => {'id': id, 'name': name, 'size': size, 'tiles': [for (final t in tiles) t.toJson()]};
  static KvLayout of(Map j) => KvLayout(j['id'], j['name'], [for (final t in j['tiles']) KvTile.of(t)], size: j['size'] ?? 4);
}

/// Every tile asks for itself: a right for one is never a right for its neighbour.
bool kvTileOpen(KvEngine g, KvSession s, KvTile t, bool Function(String peer) mayScreen) => switch (t.kind) {
      KvTileKind.camera => g.gate.may(s, KvPerm.live, branch: t.branch, channel: t.ref),
      KvTileKind.screen => mayScreen(t.ref),
      KvTileKind.sales || KvTileKind.stock => g.gate.may(s, KvPerm.owner, branch: t.branch),
      KvTileKind.alerts => g.gate.may(s, KvPerm.review, branch: t.branch),
      KvTileKind.health => g.gate.may(s, KvPerm.health, branch: t.branch),
    };

/// Read only, limited in time, written in the log. It opens nothing that the user could not open before.
class KvEmergency {
  final KvGate gate;
  DateTime? until;
  KvEmergency(this.gate);
  bool get on => until != null && gate.now().isBefore(until!);
  void start(KvSession s, String branch, {Duration life = const Duration(minutes: 15)}) {
    gate.need(s, KvPerm.emergency, branch: branch);
    until = gate.now().add(life > const Duration(minutes: 30) ? const Duration(minutes: 30) : life);
    gate.audit.add(s.user, 'emergency.on', branch);
  }

  void stop(KvSession s) {
    if (until == null) return;
    until = null;
    gate.audit.add(s.user, 'emergency.off', '');
  }
}
