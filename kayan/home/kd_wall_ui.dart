// KAYAN DESK monitoring room: the live screens of the added devices side by side, like a camera wall.
// Every screen is an ordinary "view only" session of the program: same protocol, same login, and the watched
// device shows its usual "connected" notice. Nothing is recorded and no mouse, key, sound or clipboard is sent.
// The screens run only while this page is in front of the user.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart' show kvE, kvPlanWhy;
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/main.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

const String kKdWall = 'kd-wall';
const String kKdWallPer = 'kd-wall-per';
const String kKdWallAuto = 'kd-wall-auto';
const String kKdWallSound = 'kd-wall-sound';
const String kKdWallGroups = 'kd-wall-groups';
const String kKdWallGroup = 'kd-wall-group';
const int kKdWallMax = 64;

/// Seconds between pages when they turn by themselves; 0 = off.
const List<int> kKdWallTurns = [0, 10, 20, 30, 60];

/// Screens shown at a time; 0 = all. Each fills its grid without holes: 1, 2x2, 3x2, 3x3, 4x4.
const List<int> kKdWallSizes = [1, 4, 6, 9, 16, 0];

enum KdWallState { off, connecting, live, password, accept, retry, stopped, busy, ask, plan }

enum KdWallLight { live, ready, away }

extension KdWallLightLook on KdWallLight {
  Color get color => switch (this) {
        KdWallLight.live => const Color(0xFF3FCB7C),
        KdWallLight.ready => const Color(0xFFFF9F2E),
        KdWallLight.away => const Color(0xFFA3A0A8),
      };
  String get text => switch (this) {
        KdWallLight.live => kdT('يبث الآن', 'Live now'),
        KdWallLight.ready => kdT('متصل بالإنترنت، ولا يُعرض بثه', 'Online, not streaming'),
        KdWallLight.away => kdT('غير متصل بالإنترنت', 'Not online'),
      };
}

/// Names the main window knows, given to the room's own window (its device lists are empty).
Map<String, String> kdWallNames = {};

/// All known devices, by the name the user sees.
Map<String, String> kdWallKnown() => {
      ...kdWallNames,
      for (final m in [gFFI.favoritePeersModel, gFFI.recentPeersModel, gFFI.lanPeersModel])
        for (final p in m.peers)
          if (p.id.isNotEmpty) p.id: kdWallName(p.id)
    };

String kdWallName(String id) {
  try {
    final alias = bind.mainGetPeerOptionSync(id: id, key: 'alias');
    if (alias.isNotEmpty) return alias;
    for (final m in [gFFI.recentPeersModel, gFFI.favoritePeersModel, gFFI.lanPeersModel]) {
      for (final p in m.peers) {
        if (p.id == id) return p.alias.isNotEmpty ? p.alias : (p.hostname.isNotEmpty ? p.hostname : formatID(id));
      }
    }
  } catch (_) {}
  return kdWallNames[id] ?? formatID(id);
}

/// One watched device.
class KdWallTile extends ChangeNotifier {
  final String id;
  KdWallTile(this.id);

  FFI? ffi;
  KdWallState state = KdWallState.off;
  String note = '';
  Timer? _retry;
  int _fails = 0;
  bool _needsPerson = false; // the last try asked for a password or an acceptance: never repeat it by itself
  bool big = false;
  Future<void>? _closing;
  bool _gone = false;
  bool _wanted = false; // a quick page change must not leave a screen running behind it

  bool _asks = false; // opening it bothers a person there: never done by the pages turning alone

  DateTime? downSince; // lost by itself, not by us
  bool alarm = false;
  Timer? _alarmIn;
  VoidCallback? onAlarm;

  void _down({bool now = false}) {
    downSince ??= DateTime.now();
    if (alarm) return;
    if (now) {
      _raise();
    } else {
      _alarmIn ??= Timer(const Duration(seconds: 10), _raise); // a short break mends itself
    }
  }

  void _raise() {
    _alarmIn?.cancel();
    _alarmIn = null;
    if (downSince == null || _gone || alarm) return;
    alarm = true;
    notifyListeners();
    onAlarm?.call();
  }

  void _up() {
    _alarmIn?.cancel();
    _alarmIn = null;
    downSince = null;
    alarm = false;
  }

  /// Redraws "lost 3 minutes ago".
  void tick() {
    if (downSince != null && !_gone) notifyListeners();
  }

  bool? online; // what the server says; null = not known yet

  /// The three colours of the wall: streaming now, reachable but not streaming, not reachable.
  KdWallLight get light {
    if (state == KdWallState.live) return KdWallLight.live;
    if (state == KdWallState.password || state == KdWallState.accept || state == KdWallState.busy || state == KdWallState.ask) {
      return KdWallLight.ready;
    }
    return online == true ? KdWallLight.ready : KdWallLight.away;
  }

  void setOnline(bool v, {bool quiet = false}) {
    if (online == v || _gone) return;
    final was = online;
    online = v;
    if (v) {
      // back again: no need to wait for the next try
      state == KdWallState.retry ? reconnect() : _up();
    } else if (was == true && !quiet && state != KdWallState.live) {
      _down(now: true);
    }
    notifyListeners();
  }

  void _set(KdWallState s, [String n = '']) {
    if (_gone) return;
    state = s;
    note = n;
    notifyListeners();
  }

  /// Sessions of this device in the whole program, ours included.
  int get _sessions {
    var n = 0;
    for (final t in ConnType.values) {
      n += bind.peerGetSessionsCount(id: id, connType: t.index);
    }
    return n;
  }

  bool get openElsewhere => _sessions > (ffi == null ? 0 : 1);

  bool _seat = false; // a place of the plan is taken by this screen
  void _leave() {
    if (_seat) kbGet()?.leave('desk', id);
    _seat = false;
  }

  Future<void> open() async {
    _wanted = true;
    await _closing;
    if (!_wanted || _gone || ffi != null) return;
    if (openElsewhere) return _set(KdWallState.busy);
    final plan = kbGet(); // null in a build without plans; and it refuses nobody until KAYAN switches that on
    if (plan != null && !_seat) {
      final why = await plan.take('desk', id);
      if (why != null) return _wanted ? _set(KdWallState.plan, kvE(kvPlanWhy(why))) : null;
      _seat = true;
      if (!_wanted || _gone || ffi != null) return ffi == null ? _leave() : null;
      unawaited(plan.used('desk', 'room'));
    }
    _needsPerson = false;
    _set(KdWallState.connecting);
    initSharedStates(id);
    ConnectionTypeState.init(id);
    final f = FFI(null, kdWall: _event);
    ffi = f;
    f.imageModel.addCallbackOnFirstImage((_) {
      if (ffi != f) return;
      _fails = 0;
      _needsPerson = false;
      _up();
      _set(KdWallState.live);
      _tune();
    });
    f.start(id, kdViewOnly: true);
  }

  /// Small pictures need little: 5 a second at low quality. The enlarged one gets more.
  Future<void> _tune() async {
    final f = ffi;
    if (f == null || state != KdWallState.live) return;
    try {
      // the order matters: choosing a quality puts the speed back to 30
      await bind.sessionSetImageQuality(sessionId: f.sessionId, value: big ? 'balanced' : 'low');
      await bind.sessionSetCustomFps(sessionId: f.sessionId, fps: big ? 15 : 5);
    } catch (e) {
      debugPrint('wall tune: $e');
    }
  }

  void setBig(bool v) {
    if (big == v) return;
    big = v;
    _tune();
  }

  /// What the engine says about this session. Returns true when the wall has dealt with it, so that no window opens.
  bool _event(Map<String, dynamic> evt) {
    const pass = {
      'peer_info', 'sync_peer_info', 'sync_platform_additions', 'connection_ready', 'switch_display', //
      'cursor_position', 'permission', 'update_quality_status'
    };
    final name = evt['name'];
    if (pass.contains(name)) return false;
    if (name == 'screenshot') {
      _shot?.complete('${evt['msg'] ?? ''}');
      _shot = null;
      return true;
    }
    if (name == 'close_connection') {
      _lost('', again: false);
      return true;
    }
    if (name != 'msgbox') return true;
    final type = '${evt['type']}', title = '${evt['title']}', text = '${evt['text']}';
    if (type == 'input-password' || type == 're-input-password') {
      _needsPerson = _asks = true;
      _set(KdWallState.password,
          type == 're-input-password' ? kdT('كلمة السر غير صحيحة.', 'Wrong password.') : '');
    } else if (type == 'wait-remote-accept-nook') {
      _needsPerson = _asks = true;
      _set(KdWallState.accept);
    } else if (type == 'restarting' || type == 'restarting-show') {
      _lost(translate('Connection Error'), again: true);
    } else if (type == 'input-2fa') {
      _lost(kdT('هذا الجهاز يطلب رمز تحقق. افتحه من صفحة الاتصال.', 'This device asks for a code. Open it from Connect.'),
          again: false);
    } else if (type.contains('error')) {
      final byPerson = text.contains('Closed manually') || text.contains('not allowed');
      _lost(byPerson ? kdT('أُغلقت المشاهدة من الجهاز نفسه.', 'Closed on the device itself.') : translate(text),
          again: title == 'Connection Error' && !byPerson);
    }
    return true;
  }

  void _lost(String why, {required bool again}) {
    if (ffi == null) return;
    _retry?.cancel();
    if (why == translate('Remote desktop is offline')) online = false;
    if (again && state == KdWallState.live) _down();
    if (!again || _needsPerson) return _set(KdWallState.stopped, why);
    _set(KdWallState.retry, why);
    _fails++;
    _retry = Timer(Duration(seconds: math.min(60, 5 * _fails)), reconnect);
  }

  void reconnect() {
    _retry?.cancel();
    final f = ffi;
    if (f == null) {
      open();
      return;
    }
    if (openElsewhere) {
      close(KdWallState.busy);
      return;
    }
    _needsPerson = false;
    _set(KdWallState.connecting);
    bind.sessionReconnect(sessionId: f.sessionId, forceRelay: false);
  }

  /// A page that turned by itself: say what is needed instead of asking the device's owner again.
  void hold() => _asks ? _set(KdWallState.ask) : open();

  Completer<String>? _shot;

  /// Saves the full picture the device has now. Returns the file, or throws a text for the user.
  Future<String> snapshot() async {
    final f = ffi;
    if (f == null || state != KdWallState.live || _shot != null) throw kdT('انتظر حتى تظهر الشاشة.', 'Wait for the screen.');
    if (bind.sessionGetCommonSync(sessionId: f.sessionId, key: 'is_screenshot_supported', param: '') != 'true') {
      throw kdT('حدّث KAYAN DESK على هذا الجهاز لحفظ الصور.', 'Update KAYAN DESK on this device to save pictures.');
    }
    final wait = _shot = Completer<String>();
    try {
      await bind.sessionTakeScreenshot(sessionId: f.sessionId, display: math.max(0, f.ffiModel.pi.currentDisplay));
      final why = await wait.future.timeout(const Duration(seconds: 12),
          onTimeout: () => kdT('لم تصل الصورة من الجهاز.', 'The device sent no picture.'));
      if (why.isNotEmpty) throw translate(why);
    } finally {
      _shot = null;
    }
    final now = DateTime.now().toString().substring(0, 19).replaceAll(':', '-');
    final name = kdWallName(id).replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    final file = '${await KdWall.pictures()}${Platform.pathSeparator}$name $now.png';
    final bad = await bind.sessionHandleScreenshot(sessionId: f.sessionId, action: '0:$file');
    if (bad.isNotEmpty) throw bad;
    return file;
  }

  void login(String password, bool remember) {
    final f = ffi;
    if (f == null) return;
    if (remember) _asks = false;
    _set(KdWallState.connecting);
    bind.sessionLogin(sessionId: f.sessionId, osUsername: '', osPassword: '', password: password, remember: remember);
  }

  Future<void> close([KdWallState after = KdWallState.off]) {
    _wanted = false;
    _retry?.cancel();
    if (online != false) _up();
    _leave();
    final f = ffi;
    if (f == null) {
      _set(after);
      return _closing ?? Future.value();
    }
    ffi = null;
    _fails = 0;
    _set(after);
    return _closing = () async {
      try {
        await kdWallGiveBack(f.sessionId, id);
        await f.textureModel.onRemotePageDispose(true);
        f.imageModel.disposeImage();
        await f.close();
      } catch (e) {
        debugPrint('wall close: $e');
      }
      if (ffi == null) {
        ConnectionTypeState.delete(id);
        await removeSharedStates(id);
      }
    }();
  }

  Future<void> remove() async {
    _gone = true;
    _up();
    await close();
  }
}

class KdWallGroup {
  String name;
  final Set<String> ids;
  KdWallGroup(this.name, Iterable<String> ids) : ids = ids.toSet();
}

/// The whole wall. One for each window: the main one, and the room's own window when the user opens it.
class KdWall extends ChangeNotifier {
  static KdWall? _one;
  static KdWall get one => _one ??= KdWall._();
  KdWall._() {
    load();
  }

  static String _opt(String k) => bind.mainGetLocalOption(key: k);
  static void _put(String k, String v) => bind.mainSetLocalOption(key: k, value: v);

  KdWallTile _tile(String id) => KdWallTile(id)..onAlarm = _beep;

  /// Reads the saved room, also after the other window may have changed it.
  void load() {
    for (final t in tiles) {
      t.remove();
    }
    tiles.clear();
    groups.clear();
    bigId = null;
    page = 0;
    try {
      final list = jsonDecode(_opt(kKdWall));
      if (list is List) {
        for (final x in list.whereType<String>().toSet().take(kKdWallMax)) {
          tiles.add(_tile(x));
        }
      }
    } catch (_) {}
    try {
      final list = jsonDecode(_opt(kKdWallGroups));
      if (list is List) {
        for (final x in list) {
          groups.add(KdWallGroup('${x['n']}', List<String>.from(x['d'])));
        }
      }
    } catch (_) {}
    group = _opt(kKdWallGroup);
    if (!groups.any((g) => g.name == group)) group = '';
    final n = int.tryParse(_opt(kKdWallPer)) ?? 0;
    per = kKdWallSizes.contains(n) ? n : 0;
    final a = int.tryParse(_opt(kKdWallAuto)) ?? 0;
    auto = kKdWallTurns.contains(a) ? a : 0;
    sound = _opt(kKdWallSound) == 'Y';
  }

  // ----- groups: the same devices, a part of them at a time -----
  final List<KdWallGroup> groups = [];
  String group = ''; // '' = all devices
  KdWallGroup? get current => groups.where((g) => g.name == group).firstOrNull;
  List<KdWallTile> get scope {
    final g = current;
    return g == null ? tiles : [for (final t in tiles) if (g.ids.contains(t.id)) t];
  }

  void _saveGroups() => _put(kKdWallGroups, jsonEncode([for (final g in groups) {'n': g.name, 'd': g.ids.toList()}]));

  void pickGroup(String name) {
    if (name == group) return;
    group = name;
    page = 0;
    bigId = null;
    for (final t in tiles) {
      t.setBig(false);
    }
    _put(kKdWallGroup, name);
    _sync(ask: true);
  }

  /// Adds a group, or changes [old].
  void saveGroup(String name, Set<String> ids, [KdWallGroup? old]) {
    if (old == null) {
      groups.add(KdWallGroup(name, ids));
    } else {
      if (group == old.name) {
        group = name;
        _put(kKdWallGroup, name);
      }
      old.name = name;
      old.ids
        ..clear()
        ..addAll(ids);
    }
    _saveGroups();
    old == null ? pickGroup(name) : _sync();
  }

  void dropGroup(KdWallGroup g) {
    groups.remove(g);
    _saveGroups();
    group == g.name ? pickGroup('') : notifyListeners();
  }

  /// Puts a device where another one is.
  void move(String id, String to) {
    final a = tiles.indexWhere((t) => t.id == id), b = tiles.indexWhere((t) => t.id == to);
    if (a < 0 || b < 0 || a == b) return;
    tiles.insert(b, tiles.removeAt(a));
    _save();
    _sync();
  }

  // ----- pages that turn by themselves -----
  int auto = 0;
  Timer? _turn;
  void setAuto(int seconds) {
    auto = seconds;
    _put(kKdWallAuto, '$seconds');
    _arm();
    notifyListeners();
  }

  void _arm() {
    _turn?.cancel();
    _turn = null;
    if (!running || auto == 0 || pages < 2 || bigId != null) return;
    _turn = Timer(Duration(seconds: auto), () {
      page = (page + 1) % pages;
      _sync(turned: true);
    });
  }

  // ----- a device that went away -----
  bool sound = false;
  DateTime _lastBeep = DateTime(2000);
  void setSound(bool v) {
    sound = v;
    _put(kKdWallSound, v ? 'Y' : 'N');
    if (v) SystemSound.play(SystemSoundType.alert); // so that the user knows it
    notifyListeners();
  }

  void _beep() {
    final now = DateTime.now();
    if (sound && now.difference(_lastBeep).inSeconds.abs() >= 3) {
      _lastBeep = now;
      SystemSound.play(SystemSoundType.alert);
    }
    notifyListeners();
  }

  /// Turns to the page of this device.
  void reveal(String id) {
    if (bigId != null) enlarge(null);
    if (!scope.any((t) => t.id == id)) pickGroup('');
    final i = scope.indexWhere((t) => t.id == id);
    if (i < 0 || per == 0) return;
    page = i ~/ per;
    _sync(ask: true);
  }

  // ----- pictures -----
  @visibleForTesting
  static String? picturesFolder;
  static Future<String> pictures() async {
    var base = picturesFolder;
    if (base == null) {
      try {
        base = await PathProviderWindows().getPath('{33E28130-4E1E-4676-835A-98395C3BC3BB}'); // the user's Pictures
      } catch (_) {}
      base ??= '${Platform.environment['USERPROFILE'] ?? Directory.current.path}\\Pictures';
    }
    final d = Directory('$base${Platform.pathSeparator}KAYAN DESK');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  // ----- the room in a window of its own: that window streams, the main one only answers its questions -----
  int? windowId; // main window only: the room's window while it is open

  Future<void> openWindow() async {
    if (windowId != null) return showWindow();
    await stop();
    kdWallNames = kdWallKnown();
    final all = jsonEncode({'type': WindowType.KdWall.index, 'id': '', 'names': kdWallNames});
    windowId = await rustDeskWinManager.kdOpenWall(all, kdT('غرفة المتابعة', 'Monitoring room'));
    notifyListeners();
  }

  Future<void> showWindow() async {
    final w = WindowController.fromWindowId(windowId!);
    await w.show();
    await w.focus();
  }

  Future<void> closeWindow() async {
    try {
      await DesktopMultiWindow.invokeMethod(windowId!, 'kd_wall_hide', '');
    } catch (e) {
      debugPrint('wall window: $e');
      _windowClosed();
    }
  }

  void _windowClosed() {
    windowId = null;
    load();
    notifyListeners();
  }

  /// Messages from the room's window to the main one.
  Future<dynamic> fromWindow(String method, dynamic arg) async {
    if (method == 'kd_wall_ask') {
      bind.queryOnlines(ids: List<String>.from(jsonDecode(arg)));
    } else if (method == 'kd_wall_closed') {
      _windowClosed();
    }
  }

  int per = 0; // screens at a time, 0 = all
  int page = 0;
  int get pages => per == 0 ? 1 : math.max(1, (scope.length / per).ceil());

  /// Only these stream: devices on other pages use no internet and see no connection.
  List<KdWallTile> get shown => per == 0 ? scope : scope.skip(page * per).take(per).toList();

  void setPer(int n) {
    if (n == per) return;
    final first = page * per; // stay near the same devices
    per = n;
    page = n == 0 ? 0 : first ~/ n;
    _put(kKdWallPer, '$n');
    _sync(ask: true);
  }

  void go(int step) {
    if (pages < 2) return;
    page = (page + step) % pages;
    _sync(ask: true);
  }

  /// Starts what is shown and stops the rest. [ask]: the user did it, so a device may ask its owner again.
  void _sync({bool turned = false, bool ask = false}) {
    page = page.clamp(0, pages - 1);
    final now = shown.toSet();
    for (final t in tiles) {
      if (!running || !now.contains(t)) {
        if (t.state != KdWallState.off) t.close();
      } else if (t.state == KdWallState.off) {
        turned ? t.hold() : t.open();
      } else if (t.state == KdWallState.ask && ask) {
        t.open();
      }
    }
    _arm();
    notifyListeners();
  }

  final List<KdWallTile> tiles = [];
  bool running = false;
  String? bigId;
  Timer? _watch;

  @visibleForTesting
  static void reset() {
    _one?.stop();
    _one = null;
  }

  /// Called before any other session to this device opens, so that two sessions never change its settings together.
  static Future<void> yieldTo(String id) async {
    final w = _one;
    if (w == null) return;
    if (w.windowId != null) {
      try {
        await DesktopMultiWindow.invokeMethod(w.windowId!, 'kd_wall_yield', id).timeout(const Duration(seconds: 6));
      } catch (e) {
        debugPrint('wall yield: $e');
      }
      return;
    }
    for (final t in w.tiles) {
      if (t.id == id) await t.close(w.running && w.shown.contains(t) ? KdWallState.busy : KdWallState.off);
    }
  }

  Future<void> _save() => bind.mainSetLocalOption(key: kKdWall, value: jsonEncode([for (final t in tiles) t.id]));

  void add(Iterable<String> ids) {
    final g = current;
    if (g != null) {
      g.ids.addAll(ids);
      _saveGroups();
    }
    for (final id in ids) {
      if (tiles.length >= kKdWallMax || tiles.any((t) => t.id == id)) continue;
      tiles.add(_tile(id));
      page = pages - 1; // show what was just added
    }
    _save();
    _sync();
    askOnline();
  }

  void remove(String id) {
    if (bigId == id) enlarge(null);
    final i = tiles.indexWhere((t) => t.id == id);
    if (i < 0) return;
    tiles.removeAt(i).remove();
    for (final g in groups) {
      g.ids.remove(id);
    }
    _saveGroups();
    _save();
    _sync();
  }

  bool _quiet = true; // the first answer after a break is news, not an alarm
  void askOnline({bool quiet = false}) {
    if (quiet) _quiet = true;
    if (tiles.isEmpty) return;
    final ids = [for (final t in tiles) t.id];
    if (kWindowType == WindowType.KdWall) {
      // the answers of the server come to the main window
      rustDeskWinManager.call(WindowType.Main, 'kd_wall_ask', jsonEncode(ids));
    } else {
      bind.queryOnlines(ids: ids);
    }
  }

  void noteOnline(Map<String, dynamic> evt) {
    if (windowId != null) {
      DesktopMultiWindow.invokeMethod(
              windowId!, 'kd_wall_online', jsonEncode({'onlines': evt['onlines'], 'offlines': evt['offlines']}))
          .catchError((e) => debugPrint('wall online: $e'));
      return;
    }
    final on = '${evt['onlines'] ?? ''}'.split(',').toSet(), off = '${evt['offlines'] ?? ''}'.split(',').toSet();
    var ours = false;
    for (final t in tiles) {
      final yes = on.contains(t.id);
      if (!yes && !off.contains(t.id)) continue;
      ours = true;
      t.setOnline(yes, quiet: _quiet);
    }
    if (ours) _quiet = false;
  }

  void enlarge(String? id) {
    bigId = id;
    for (final t in tiles) {
      t.setBig(t.id == id);
    }
    _arm();
    notifyListeners();
  }

  void start() {
    if (running || windowId != null) return;
    running = true;
    for (final t in shown) {
      t.open();
    }
    // a device opened for control in another window comes back to the wall when that window closes
    _watch = Timer.periodic(const Duration(seconds: 2), (_) {
      for (final t in shown) {
        if (t.state == KdWallState.busy) {
          final since = _busySince.putIfAbsent(t.id, () => DateTime.now());
          final seen = t.openElsewhere;
          if (seen) _busySeen.add(t.id);
          // the other window needs a moment to appear
          if (!seen && (_busySeen.contains(t.id) || DateTime.now().difference(since) > const Duration(seconds: 15))) {
            _busySeen.remove(t.id);
            _busySince.remove(t.id);
            t.open();
          }
        } else {
          _busySince.remove(t.id);
          _busySeen.remove(t.id);
        }
      }
    });
    _arm();
    notifyListeners();
  }

  final Map<String, DateTime> _busySince = {};
  final Set<String> _busySeen = {};

  Future<void> stop() async {
    _watch?.cancel();
    _watch = null;
    _turn?.cancel();
    _turn = null;
    running = false;
    final all = [for (final t in tiles) t.close()];
    if (hasListeners) notifyListeners();
    await Future.wait(all);
  }
}

/// Columns that give the largest 16:9 pictures in this space.
int kdWallColumns(int n, Size box, {double gap = 3}) {
  var best = 1;
  var area = 0.0;
  for (var c = 1; c <= n; c++) {
    final rows = (n / c).ceil();
    final w = (box.width - gap * (c - 1)) / c;
    final h = (box.height - gap * (rows - 1)) / rows;
    if (w <= 0 || h <= 0) continue;
    final pw = math.min(w, h * 16 / 9);
    // nearly as large with more columns: take it, wide rows leave no empty sides
    if (pw * pw > area * 0.85) {
      area = math.max(area, pw * pw);
      best = c;
    }
  }
  return best;
}

class KdWallPage extends StatefulWidget {
  final bool window; // in the room's own window
  const KdWallPage({Key? key, this.window = false}) : super(key: key);

  @override
  State<KdWallPage> createState() => _KdWallPageState();
}

class _KdWallPageState extends State<KdWallPage> with MultiWindowListener, WindowListener {
  static const _grace = Duration(seconds: 30);
  final wall = KdWall.one;
  late final Worker _tab;
  Timer? _leaving, _ask;
  bool _hidden = false, _byHand = false;

  bool get _here => (widget.window || kdTop.value == 2) && !_hidden;

  @override
  void initState() {
    super.initState();
    wall.addListener(_draw);
    if (widget.window) {
      DesktopMultiWindow.addListener(this);
      rustDeskWinManager.setMethodHandler(_fromMain);
    } else {
      windowManager.addListener(this);
      platformFFI.registerEventHandler('callback_query_onlines', 'kd-wall', (evt) async => wall.noteOnline(evt), replace: true);
    }
    _ask = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_here || wall.windowId != null) return;
      wall.askOnline();
      for (final t in wall.tiles) {
        t.tick();
      }
    });
    _tab = ever(kdTop, (_) => _look());
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  /// The main window speaks to the room's window.
  Future<dynamic> _fromMain(MethodCall call, int from) async {
    switch (call.method) {
      case 'kd_wall_online':
        wall.noteOnline(jsonDecode(call.arguments));
      case 'kd_wall_yield':
        await KdWall.yieldTo(call.arguments);
      case 'kd_wall_show':
        kdWallNames = Map<String, String>.from(jsonDecode(call.arguments)['names']);
        wall.load();
        _hidden = false;
        _look();
        _draw();
      case 'kd_wall_hide':
        await _closeWindow();
      case kWindowActionRebuild:
        reloadCurrentWindow();
    }
  }

  // closing the room's window: its screens stop, and the page in the main window works again
  bool _closing = false;
  Future<void> _closeWindow() async {
    if (_closing) return;
    _closing = true;
    try {
      if (stateGlobal.fullscreen.value) await _full(false);
      await saveWindowPosition(WindowType.KdWall, windowId: kWindowId, flush: true);
      _hidden = true;
      await wall.stop();
      await WindowController.fromWindowId(kWindowId!).hide();
      await rustDeskWinManager.call(WindowType.Main, 'kd_wall_closed', '');
      await rustDeskWinManager.call(WindowType.Main, kWindowEventHide, {'id': kWindowId!});
    } finally {
      _closing = false;
    }
  }

  @override
  void dispose() {
    _leaving?.cancel();
    _ask?.cancel();
    _tab.dispose();
    if (widget.window) {
      DesktopMultiWindow.removeListener(this);
    } else {
      windowManager.removeListener(this);
      platformFFI.unregisterEventHandler('callback_query_onlines', 'kd-wall');
    }
    wall.removeListener(_draw);
    wall.stop();
    super.dispose();
  }

  int? _was;
  void _draw() {
    if (!mounted) return;
    setState(() {});
    // the room left for its own window, or came back
    if (_was != wall.windowId) {
      _was = wall.windowId;
      _look();
    }
  }

  // nobody is looking: the screens stop after half a minute, and come back with the page
  void _look() {
    if (!mounted) return;
    if (_here) {
      _leaving?.cancel();
      _leaving = null;
      if (wall.windowId != null) return;
      wall.askOnline(quiet: true);
      if (!_byHand) wall.start();
    } else {
      _byHand = false;
      if (!wall.running) return;
      _leaving ??= Timer(_grace, () {
        _leaving = null;
        wall.stop();
      });
    }
  }

  // the whole screen for the wall, for a TV or a second monitor
  Future<void> _full(bool v) async {
    if (stateGlobal.fullscreen.value == v) return;
    stateGlobal.setFullscreen(v, procWnd: widget.window);
    if (!v && stateGlobal.isMaximized.value) stateGlobal.windowBorderWidth.value = 0;
    _draw();
    if (!widget.window) await windowManager.setFullScreen(v);
  }

  void _hide(bool v) {
    if (_hidden == v) return;
    _hidden = v;
    _look();
  }

  @override
  void onWindowClose() => widget.window ? _closeWindow() : _hide(true); // the close button only hides the main window
  @override
  void onWindowMinimize() => _hide(true);
  @override
  void onWindowRestore() => _hide(false);
  @override
  void onWindowFocus() => _hide(false);
  @override
  void onWindowMaximize() => _maxed(true);
  @override
  void onWindowUnmaximize() => _maxed(false);
  @override
  void onWindowMoved() => _maxed(null);
  @override
  void onWindowResized() => _maxed(null);

  void _maxed(bool? v) {
    if (!widget.window) return; // the main window has its own
    if (v != null) stateGlobal.setMaximized(v);
    saveWindowPosition(WindowType.KdWall, windowId: kWindowId);
    _draw();
  }

  Future<void> _shoot(KdWallTile t) async {
    try {
      final file = await t.snapshot();
      showToast(kdT('حُفظت الصورة:\n$file', 'Picture saved:\n$file'), timeout: const Duration(seconds: 5));
    } catch (e) {
      showToast('$e', timeout: const Duration(seconds: 5));
    }
  }

  // ----- menus -----
  RelativeRect _under(BuildContext at) {
    final b = at.findRenderObject() as RenderBox;
    final o = Overlay.of(at).context.findRenderObject() as RenderBox;
    final p = b.localToGlobal(Offset(0, b.size.height + 4), ancestor: o);
    return RelativeRect.fromRect(p & Size(b.size.width, 0), Offset.zero & o.size);
  }

  PopupMenuItem<VoidCallback> _item(String text, VoidCallback onTap, {bool on = false, String? end}) => PopupMenuItem(
      height: 38,
      value: onTap,
      child: Row(children: [
        Expanded(child: Text(text, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
        if (end != null) Text(end, style: const TextStyle(fontSize: 13)),
        SizedBox(width: 24, child: on ? Icon(Icons.check, size: 17, color: KdColors.of(context).accentText) : null),
      ]));

  Future<void> _options(BuildContext at, bool tight) async {
    final c = KdColors.of(context);
    final small = TextStyle(fontSize: 12.5, color: c.muted, height: 1.5);
    final pick = await showMenu<VoidCallback>(
      context: at,
      position: _under(at),
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 330),
      items: [
        PopupMenuItem(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kdT('التنقل التلقائي بين الصفحات (ثانية)', 'Turn the pages by themselves (seconds)'),
                style: TextStyle(fontSize: 14, color: c.ink)),
            const SizedBox(height: 6),
            Builder(
                builder: (menu) => KdChoices(
                    values: kKdWallTurns,
                    value: wall.auto,
                    text: (n) => n == 0 ? kdT('إيقاف', 'Off') : '$n',
                    label: (n) => n == 0 ? kdT('بدون تنقل تلقائي', 'Do not turn') : kdT('كل $n ثانية', 'Every $n seconds'),
                    onPick: (n) => Navigator.pop(menu, () => wall.setAuto(n)))),
            const SizedBox(height: 4),
            Text(kdT('يعمل عندما تكون الأجهزة أكثر من عدد الشاشات المختار.', 'Works when there are more devices than screens.'),
                style: small),
          ]),
        ),
        const PopupMenuDivider(height: 6),
        _item(kdT('صوت عند انقطاع جهاز', 'Sound when a device is lost'), () => wall.setSound(!wall.sound), on: wall.sound),
        _item(kdT('مجلد الصور المحفوظة', 'Saved pictures'), () async => launchUrl(Uri.directory(await KdWall.pictures()))),
        if (tight && !widget.window) _item(kdT('فتح في نافذة مستقلة', 'Open in its own window'), wall.openWindow),
        if (kdPlansReady()) _item(kdT('الباقات والاشتراكات', 'Plans and subscriptions'), () => kdPlansOpen(this.context)),
        const PopupMenuDivider(height: 6),
        PopupMenuItem(
            enabled: false,
            child: Text(
                kdT('للمشاهدة فقط. يظهر على كل جهاز إشعار بأنك متصل، ويتوقف البث بعد نصف دقيقة من مغادرة الغرفة.',
                    'View only. Each device shows that you are connected. Streaming stops half a minute after you leave the room.'),
                style: small)),
      ],
    );
    pick?.call();
  }

  Future<void> _groups(BuildContext at) async {
    final now = wall.current;
    final ids = {for (final t in wall.tiles) t.id};
    PopupMenuItem<VoidCallback> item(String name, String text, int n) =>
        _item(text, () => wall.pickGroup(name), on: wall.group == name, end: '$n');
    final pick = await showMenu<VoidCallback>(
      context: at,
      position: _under(at),
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 300),
      items: [
        item('', kdT('كل الأجهزة', 'All devices'), ids.length),
        for (final g in wall.groups) item(g.name, g.name, g.ids.where(ids.contains).length),
        const PopupMenuDivider(height: 6),
        _item(kdT('مجموعة جديدة…', 'New group…'), () => kdWallGroupDialog()),
        if (now != null) ...[
          _item(kdT('تعديل «${now.name}»…', 'Edit "${now.name}"…'), () => kdWallGroupDialog(now)),
          _item(kdT('حذف المجموعة (تبقى أجهزتها)', 'Delete the group (its devices stay)'), () => wall.dropGroup(now)),
        ],
      ],
    );
    pick?.call();
  }

  Widget _winButtons(KdColors c) => Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 6),
        KdIconButton(
            icon: '<path d="M5 12h14"/>',
            label: translate('Minimize'),
            color: c.ink,
            size: 15,
            onTap: () => WindowController.fromWindowId(kWindowId!).minimize()),
        KdIconButton(
            icon: '<rect x="5" y="5" width="14" height="14" rx="1.5"/>',
            label: translate(stateGlobal.isMaximized.value ? 'Restore' : 'Maximize'),
            color: c.ink,
            size: 15,
            onTap: _toggleMax),
        KdIconButton(
            icon: '<path d="M5 5l14 14M19 5L5 19"/>',
            label: translate('Close'),
            color: c.ink,
            hover: const Color(0xFFDC3C3D),
            size: 15,
            onTap: _closeWindow),
      ]);

  Future<void> _toggleMax() async => _maxed(await toggleMaximize(false));

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final tiles = wall.tiles;
    final shown = wall.shown;
    final big = tiles.where((t) => t.id == wall.bigId).toList();
    final full = stateGlobal.fullscreen.value;
    final away = wall.windowId != null; // the room is in its own window now
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => wall.bigId != null ? wall.enlarge(null) : _full(false),
        const SingleActivator(LogicalKeyboardKey.f11): () => _full(!full),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => wall.go(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => wall.go(-1),
      },
      child: Focus(
        autofocus: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 42,
            child: Stack(fit: StackFit.expand, children: [
              // its own window has no title bar: the empty parts of this one move it
              if (widget.window)
                Positioned.fill(
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) => startDragging(false),
                        onDoubleTap: full ? null : _toggleMax)),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, end: 6),
                child: LayoutBuilder(builder: (context, bar) => _bar(c, bar.maxWidth, big, full, away)),
              ),
            ]),
          ),
          Expanded(
            child: away
                ? _note(kdT('غرفة المتابعة مفتوحة في نافذتها المستقلة\nيمكنك متابعة عملك هنا والشاشات أمامك هناك.',
                    'The monitoring room is open in its own window\nYou can go on working here.'),
                    kdT('إظهار النافذة', 'Show the window'), wall.showWindow)
                : tiles.isEmpty
                    ? _note(kdT('أضف الأجهزة التي تريد مشاهدة شاشاتها\nتظهر كل الشاشات هنا مباشرة جنباً إلى جنب، للمشاهدة فقط.',
                        'Add the devices you want to watch\nTheir live screens appear here side by side, view only.'),
                        kdT('إضافة أجهزة', 'Add devices'), kdWallAddDialog)
                    : shown.isEmpty
                        ? _note(kdT('لا أجهزة في هذه المجموعة\nاخترها من أجهزة الغرفة.', 'No devices in this group\nChoose them from the room.'),
                            kdT('تعديل المجموعة', 'Edit the group'), () => kdWallGroupDialog(wall.current))
                        // one dark wall from edge to edge, thin lines between the screens
                        : ColoredBox(
                            color: const Color(0xFF3A2744),
                            child: big.isNotEmpty
                                ? KdWallScreen(key: ValueKey('big-${big.first.id}'), tile: big.first, onShoot: _shoot)
                                : LayoutBuilder(builder: (context, box) => _grid(box, shown))),
          ),
        ]),
      ),
    );
  }

  Widget _note(String text, String action, VoidCallback onAction) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: KdPanel(child: KdEmpty(icon: KdIcons.grid, text: text, action: action, onAction: onAction)));

  Widget _bar(KdColors c, double width, List<KdWallTile> big, bool full, bool away) {
    final tiles = wall.tiles;
    final buttons = widget.window && !full;
    if (away) {
      return Row(children: [
        Expanded(
            child: Text(kdT('غرفة المتابعة', 'Monitoring room'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink))),
        KdBtn(icon: KdIcons.grid, text: kdT('إعادتها إلى هنا', 'Bring it back here'), onTap: wall.closeWindow),
      ]);
    }
    final w = width - (buttons ? 105 : 0);
    final many = wall.pages > 1 && big.isEmpty;
    final tight = w < (many ? 940 : 830);
    final short = w < (many ? 1150 : 1000);
    const gap = SizedBox(width: 6);
    return Row(children: [
      if (big.isNotEmpty) ...[
        KdBtn(icon: KdIcons.grid, text: kdT('كل الشاشات', 'All screens'), onTap: () => wall.enlarge(null)),
        gap,
      ] else if (tiles.isNotEmpty) ...[
        Builder(
            builder: (at) => KdBtn(max: 130, 
                icon: _layers,
                small: tight && wall.group.isEmpty,
                text: wall.group.isEmpty ? kdT('كل الأجهزة', 'All devices') : wall.group,
                tip: kdT('المجموعات', 'Groups'),
                onTap: () => _groups(at))),
        const SizedBox(width: 10),
      ],
      Expanded(child: _WallCount(wall: wall, tiles: wall.shown, short: short)),
      if (tiles.isNotEmpty) ...[
        gap,
        Builder(
            builder: (at) => KdIconButton(
                icon: _sliders,
                label: kdT('خيارات الغرفة', 'Room options'),
                color: c.accentText,
                size: 18,
                onTap: () => _options(at, tight))),
        if (!widget.window && !tight && !full)
          KdIconButton(
              icon: _window, label: kdT('فتح في نافذة مستقلة', 'Open in its own window'), color: c.accentText, size: 18, onTap: wall.openWindow),
        KdIconButton(
            icon: full ? _less : _more,
            label: full ? kdT('إنهاء ملء الشاشة', 'Exit full screen') : kdT('ملء الشاشة', 'Full screen'),
            color: c.accentText,
            size: 17,
            onTap: () => _full(!full)),
        gap,
        if (big.isEmpty) ...[
          if (many) ...[_Pager(wall: wall), gap],
          KdChoices(
              values: kKdWallSizes,
              value: wall.per,
              text: (n) => n == 0 ? kdT('الكل', 'All') : '$n',
              label: (n) => n == 0
                  ? kdT('عرض كل الشاشات', 'Show all screens')
                  : n == 1
                      ? kdT('شاشة واحدة', 'One screen')
                      : kdT('عرض $n شاشات معاً', 'Show $n screens'),
              onPick: wall.setPer),
          gap,
        ],
        KdBtn(max: 130, 
            small: tight || (many && short),
            icon: wall.running ? _pause : _play,
            text: wall.running ? kdT('إيقاف البث', 'Stop') : kdT('تشغيل البث', 'Start'),
            onTap: () {
              _byHand = wall.running;
              wall.running ? wall.stop() : wall.start();
            }),
        gap,
      ],
      KdBtn(icon: _plus, small: tight, text: kdT('إضافة أجهزة', 'Add devices'), main: true, onTap: () => kdWallAddDialog()),
      if (buttons) _winButtons(c),
    ]);
  }

  Widget _grid(BoxConstraints box, List<KdWallTile> tiles) {
    const gap = 3.0;
    final n = tiles.length;
    final cols = kdWallColumns(n, box.biggest);
    final rows = (n / cols).ceil();
    final rest = rows * cols - n;
    // never smaller than can be read: then the wall scrolls
    final h = math.max(120.0, (box.maxHeight - gap * (rows - 1)) / rows);
    final w = (box.maxWidth - gap * (cols - 1)) / cols;
    return SingleChildScrollView(
      child: Column(children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) const SizedBox(height: gap),
          SizedBox(
            height: h,
            child: Row(children: [
              for (var i = r * cols; i < math.min(n, (r + 1) * cols); i++) ...[
                if (i > r * cols) const SizedBox(width: gap),
                SizedBox(width: w, child: KdWallScreen(key: ValueKey(tiles[i].id), tile: tiles[i], onShoot: _shoot)),
              ],
              // the free places of the last row
              if (r == rows - 1 && rest > 0) ...[const SizedBox(width: gap), const Expanded(child: _AddPlace())],
            ]),
          ),
        ]
      ]),
    );
  }

  static const _more = '<path d="M3 9V3h6M15 3h6v6M21 15v6h-6M9 21H3v-6"/>';
  static const _less = '<path d="M9 3v6H3M21 9h-6V3M15 21v-6h6M3 15h6v6"/>';
  static const _layers = '<path d="M12 3l9 5-9 5-9-5z"/><path d="M3 12.500l9 5 9-5"/><path d="M3 17l9 5 9-5"/>';
  static const _sliders = '<path d="M4 7h9M18 7h2M4 17h2M11 17h9"/><circle cx="15.500" cy="7" r="2.300"/><circle cx="8.500" cy="17" r="2.300"/>';
  static const _window = '<path d="M10 5H5.500C4.700 5 4 5.700 4 6.500v12c0 .8.7 1.500 1.500 1.500h12c.8 0 1.500-.7 1.500-1.500V14"/><path d="M14 4h6v6M20 4l-9 9"/>';
}

const _pause = '<path d="M8 5v14M16 5v14"/>';
const _play = '<path d="M7 4.500l12 7.500-12 7.500z"/>';

const _plus = '<path d="M12 4.500v15M4.500 12h15"/>';
const _dark = Color(0xFF1B1020);

/// An empty place of the wall: one press fills it.
class _AddPlace extends StatelessWidget {
  const _AddPlace();

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF241630),
        child: InkWell(
          onTap: () => kdWallAddDialog(),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const KdIcon(_plus, size: 26, color: kdCardGold),
              const SizedBox(height: 6),
              Text(kdT('إضافة جهاز', 'Add a device'), style: const TextStyle(fontSize: 13.5, color: Color(0xFFD9C8DE))),
            ]),
          ),
        ),
      );
}

/// How many are live, waiting and lost, kept right while single screens change.
class _WallCount extends StatelessWidget {
  final KdWall wall;
  final List<KdWallTile> tiles;
  final bool short; // numbers only, the words in a tooltip
  const _WallCount({required this.wall, required this.tiles, required this.short});

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    if (wall.tiles.isEmpty) {
      return Text(kdT('غرفة المتابعة', 'Monitoring room'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink));
    }
    return AnimatedBuilder(
        animation: Listenable.merge(wall.tiles),
        builder: (context, _) {
          final total = tiles.length;
          int lit(KdWallLight l) => tiles.where((t) => t.light == l).length;
          final live = lit(KdWallLight.live), ready = lit(KdWallLight.ready), away = lit(KdWallLight.away);
          final lost = [for (final t in wall.tiles) if (t.alarm) t]; // of the whole room, also from other pages
          Widget part(Color dot, String words, String number, {VoidCallback? onTap, bool strong = false}) {
            final row = Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(short ? number : words,
                  style: TextStyle(fontSize: 13, fontWeight: strong ? FontWeight.w500 : null, color: strong ? dot : c.muted)),
            ]);
            return Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Tooltip(
                  message: words,
                  child: onTap == null ? row : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(4), child: row)),
            );
          }

          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (short)
                part(KdWallLight.live.color, kdT('مباشر الآن: $live من $total', 'Live now: $live of $total'), '$live')
              else
                Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: Text(kdT('مباشر الآن: $live من $total', 'Live now: $live of $total'),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink))),
              if (lost.isNotEmpty)
                part(const Color(0xFFD8343B), kdT('انقطع: ${lost.length}', 'Lost: ${lost.length}'), '${lost.length}',
                    strong: true, onTap: () => wall.reveal(lost.first.id)),
              if (ready > 0) part(KdWallLight.ready.color, kdT('متصل ولا يبث: $ready', 'Online: $ready'), '$ready'),
              if (away > 0) part(KdWallLight.away.color, kdT('غير متصل: $away', 'Not online: $away'), '$away'),
            ]),
          );
        });
  }
}

/// One joined row of choices.
class KdChoices extends StatelessWidget {
  final List<int> values;
  final int value;
  final String Function(int) text, label;
  final void Function(int) onPick;
  const KdChoices({required this.values, required this.value, required this.text, required this.label, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Container(
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.fieldBorder)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final n in values)
          Tooltip(
            message: label(n),
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 500),
            child: Semantics(
              button: true,
              selected: n == value,
              label: label(n),
              excludeSemantics: true,
              onTap: () => onPick(n),
              child: DecoratedBox(
                decoration: n == value ? BoxDecoration(gradient: kdBtnFill, borderRadius: BorderRadius.circular(6)) : const BoxDecoration(),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => onPick(n),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 28),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      child: Text(text(n),
                          style: TextStyle(
                              fontSize: 13.5,
                              height: 1.2,
                              fontWeight: FontWeight.w500,
                              color: n == value ? Colors.white : c.accentText)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _Pager extends StatelessWidget {
  final KdWall wall;
  const _Pager({required this.wall});

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    const left = '<path d="M15 5l-7 7 7 7"/>', right = '<path d="M9 5l7 7-7 7"/>';
    final ar = kdIsAr();
    Widget b(String icon, String label, VoidCallback onTap, {bool? on}) => KdIconButton(
        icon: icon,
        label: label,
        toggled: on,
        background: on == true ? c.select : null,
        color: c.accentText,
        size: 15,
        box: 26,
        boxH: 30,
        stroke: 2,
        onTap: onTap);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      b(ar ? right : left, kdT('الشاشات السابقة', 'Previous screens'), () => wall.go(-1)),
      Text('${wall.page + 1} / ${wall.pages}',
          textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.ink)),
      b(ar ? left : right, kdT('الشاشات التالية', 'Next screens'), () => wall.go(1)),
      b(
          KdIcons.refresh,
          wall.auto > 0
              ? kdT('إيقاف التنقل التلقائي (كل ${wall.auto} ثانية)', 'Stop turning (every ${wall.auto} seconds)')
              : kdT('تنقل تلقائي بين الصفحات', 'Turn the pages by themselves'),
          () => wall.setAuto(wall.auto > 0 ? 0 : 20),
          on: wall.auto > 0),
    ]);
  }
}

class KdBtn extends StatelessWidget {
  final String icon, text;
  final String? tip;
  final VoidCallback onTap;
  final bool main, small; // small: the icon alone, the words in its tooltip
  final double max; // of the words
  const KdBtn({required this.icon, required this.text, required this.onTap, this.tip, this.main = false, this.small = false, this.max = 260});

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final ink = main ? Colors.white : c.accentText;
    final body = Container(
      height: 32,
      decoration: main
          ? BoxDecoration(gradient: kdBtnFill, borderRadius: BorderRadius.circular(8))
          : BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.fieldBorder)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              KdIcon(icon, size: 15, color: ink, stroke: 2),
              if (!small) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: max),
                    child: Text(text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: ink))),
              ],
            ]),
          ),
        ),
      ),
    );
    final t = tip ?? (small ? text : null);
    return t == null ? body : Tooltip(message: t, child: Semantics(button: true, label: small ? t : null, child: body));
  }
}

/// One screen of the wall: the picture fills the whole place, the name and the buttons lie on it.
class KdWallScreen extends StatefulWidget {
  final KdWallTile tile;
  final void Function(KdWallTile)? onShoot;
  const KdWallScreen({Key? key, required this.tile, this.onShoot}) : super(key: key);

  @override
  State<KdWallScreen> createState() => _KdWallScreenState();
}

class _KdWallScreenState extends State<KdWallScreen> {
  bool _over = false;
  KdWallTile get tile => widget.tile;

  @override
  Widget build(BuildContext context) {
    final wall = KdWall.one;
    return AnimatedBuilder(
      animation: tile,
      builder: (context, _) {
        final live = tile.state == KdWallState.live;
        final waits = tile.state == KdWallState.password || tile.state == KdWallState.accept;
        final name = kdWallName(tile.id);
        final box = BoxDecoration(color: const Color(0xB81B1020), borderRadius: BorderRadius.circular(5));
        const white = Color(0xFFF8F1F6);
        final screen = MouseRegion(
          onEnter: (_) => setState(() => _over = true),
          onExit: (_) => setState(() => _over = false),
          child: Material(
            color: _dark,
            child: Stack(fit: StackFit.expand, children: [
              if (tile.ffi != null) KdWallPicture(ffi: tile.ffi!),
              if (!live) _status(context),
              if (live)
                Material(
                    color: Colors.transparent,
                    child: InkWell(
                        hoverColor: Colors.transparent, onTap: () => wall.enlarge(wall.bigId == tile.id ? null : tile.id))),
              if (_over || waits)
                IgnorePointer(
                    child: DecoratedBox(
                        decoration: BoxDecoration(border: Border.all(color: kdCardGold, width: _over ? 2 : 1)))),
              if (tile.alarm) const _Alarm(),
              PositionedDirectional(
                top: 5,
                start: 5,
                end: 5,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: Tooltip(
                        message: '${formatID(tile.id)}\n${tile.light.text}',
                        child: Container(
                          height: 19,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: box,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: tile.light.color)),
                            const SizedBox(width: 6),
                            Flexible(
                                child: Text(name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w500, color: white))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 120),
                    opacity: _over ? 1 : 0.85,
                    child: Container(
                      height: 19,
                      decoration: box,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (live && widget.onShoot != null)
                          KdIconButton(
                              icon: _camera,
                              label: kdT('حفظ صورة: $name', 'Save a picture: $name'),
                              color: white,
                              size: 13,
                              box: 25,
                              boxH: 19,
                              onTap: () => widget.onShoot!(tile)),
                        KdIconButton(
                            icon: KdIcons.click,
                            label: kdT('فتح للتحكم: $name', 'Open for control: $name'),
                            color: white,
                            size: 13,
                            box: 25,
                            boxH: 19,
                            onTap: () => connect(context, tile.id)),
                        KdIconButton(
                            icon: _x,
                            label: kdT('إزالة من الغرفة: $name', 'Remove from the room: $name'),
                            color: white,
                            size: 10,
                            box: 23,
                            boxH: 19,
                            onTap: () => wall.remove(tile.id)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        );
        // drag a screen onto another to put it there
        return DragTarget<String>(
          onWillAcceptWithDetails: (d) => d.data != tile.id,
          onAcceptWithDetails: (d) => wall.move(d.data, tile.id),
          builder: (context, over, _) => Draggable<String>(
            data: tile.id,
            maxSimultaneousDrags: wall.bigId == null ? 1 : 0,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: Material(
                color: const Color(0xFF552966),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Text(name, style: const TextStyle(fontSize: 13, color: white)))),
            child: over.isEmpty
                ? screen
                : Stack(fit: StackFit.expand, children: [
                    screen,
                    IgnorePointer(
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: const Color(0x55E0B04B), border: Border.all(color: kdCardGold, width: 3)))),
                  ]),
          ),
        );
      },
    );
  }

  static const _camera =
      '<path d="M4 7.500h3l1.700-2.500h6.600L17 7.500h3c.8 0 1.500.7 1.500 1.500v9c0 .8-.7 1.500-1.500 1.500H4c-.8 0-1.500-.7-1.500-1.500V9c0-.8.7-1.500 1.500-1.500z"/><circle cx="12" cy="13" r="3.600"/>';
  static const _x = '<path d="M5 5l14 14M19 5L5 19"/>';

  Widget _status(BuildContext context) {
    final (String said, String? button, VoidCallback? onTap) = switch (tile.state) {
      KdWallState.off => (kdT('البث متوقف', 'Stopped'), null, null),
      KdWallState.connecting => (kdT('جارٍ الاتصال…', 'Connecting…'), null, null),
      KdWallState.password => (
          tile.note.isNotEmpty
              ? tile.note
              : kdT('اكتب كلمة سر الجهاز، أو يُقبل الطلب منه.', 'Enter its password, or accept on the device.'),
          kdT('كلمة السر', 'Password'),
          () => kdWallPasswordDialog(tile)
        ),
      KdWallState.accept => (kdT('بانتظار القبول على الجهاز…', 'Waiting for the device to accept…'), null, null),
      KdWallState.retry => (
          '${tile.note.isEmpty ? kdT('انقطع الاتصال', 'Connection lost') : tile.note}\n${kdT('ستُعاد المحاولة تلقائياً', 'Trying again by itself')}',
          kdT('الآن', 'Now'),
          tile.reconnect
        ),
      KdWallState.stopped => (
          tile.note.isEmpty ? kdT('انتهت المشاهدة', 'Ended') : tile.note,
          kdT('إعادة المحاولة', 'Try again'),
          tile.reconnect
        ),
      KdWallState.busy => (kdT('مفتوح في نافذة أخرى\nيعود هنا عند إغلاقها', 'Open in another window\nIt returns here when closed'), null, null),
      KdWallState.ask => (
          kdT('يحتاج كلمة سر أو قبولاً من الجهاز', 'It needs a password or an acceptance'),
          kdT('اتصال', 'Connect'),
          tile.reconnect
        ),
      KdWallState.plan => (tile.note, kdT('الباقات', 'Plans'), () => kdPlansOpen(context)),
      KdWallState.live => ('', null, null),
    };
    final down = tile.downSince;
    final text = down == null ? said : '${kdT('انقطع', 'Lost')} ${kdAgo(down.millisecondsSinceEpoch)}\n$said';
    final icon = switch (tile.state) {
      KdWallState.password || KdWallState.accept || KdWallState.ask => KdIcons.shield,
      KdWallState.retry || KdWallState.connecting => KdIcons.refresh,
      _ => KdIcons.monitor,
    };
    return Container(
      color: const Color(0xCC1B1020),
      padding: const EdgeInsets.only(top: 24),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                KdIcon(icon, size: 24, color: const Color(0xFF9C8AA3)),
                const SizedBox(height: 6),
                Text(text,
                    textAlign: TextAlign.center,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFFF5EDF2))),
                if (button != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: kdCardGold,
                            backgroundColor: Colors.transparent,
                            side: const BorderSide(color: kdCardGold),
                            minimumSize: const Size(90, 34),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
                        onPressed: onTap,
                        child: Text(button)),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A red frame around a device that went away: it flashes for a few seconds, then stays until the device is back.
class _Alarm extends StatefulWidget {
  const _Alarm();

  @override
  State<_Alarm> createState() => _AlarmState();
}

class _AlarmState extends State<_Alarm> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 500), value: 1);
  Timer? _end;

  @override
  void initState() {
    super.initState();
    _c.repeat(reverse: true);
    _end = Timer(const Duration(seconds: 8), () => _c.animateTo(1));
  }

  @override
  void dispose() {
    _end?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
      child: FadeTransition(
          opacity: _c, child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: const Color(0xFFFF4B52), width: 3)))));
}

/// The room in a window of its own, for a second monitor or a TV.
class KdWallWindow extends StatelessWidget {
  final Map<String, dynamic> params;
  KdWallWindow({Key? key, required this.params}) : super(key: key) {
    kdWallNames = Map<String, String>.from(params['names'] ?? {});
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Obx(() {
      final edge = stateGlobal.windowBorderWidth.value;
      return SubWindowDragToResizeArea(
        resizeEdgeSize: stateGlobal.resizeEdgeSize.value,
        enableResizeEdges: subWindowManagerEnableResizeEdges,
        windowId: stateGlobal.windowId,
        child: Container(
          decoration: BoxDecoration(border: edge == 0 ? null : Border.all(color: c.border, width: edge)),
          child: Scaffold(backgroundColor: c.bar, body: const KdWallPage(window: true)),
        ),
      );
    });
  }
}

/// The picture of one session, fitted into its tile. It takes no mouse or keys, so nothing can reach the device.
class KdWallPicture extends StatelessWidget {
  final FFI ffi;
  const KdWallPicture({Key? key, required this.ffi}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedBuilder(
          animation: Listenable.merge([ffi.imageModel, ffi.ffiModel]),
          builder: (context, _) {
            final pi = ffi.ffiModel.pi;
            final rect = ffi.ffiModel.rect;
            if (rect == null || rect.width <= 0 || rect.height <= 0) return const SizedBox();
            final texture = ffi.imageModel.useTextureRender || pi.forceTextureRender;
            final image = ffi.imageModel.image;
            return Center(
              child: AspectRatio(
                aspectRatio: rect.width / rect.height,
                child: Stack(fit: StackFit.expand, children: [
                  if (texture)
                    Obx(() {
                      final t = ffi.textureModel.getTextureId(pi.currentDisplay).value;
                      return t < 0 ? const SizedBox() : Texture(textureId: t, filterQuality: FilterQuality.medium);
                    })
                  else if (image != null)
                    RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                  RepaintBoundary(child: CustomPaint(painter: _Pointer(ffi.cursorModel, rect))),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Where the mouse of the watched device is.
class _Pointer extends CustomPainter {
  final CursorModel cursor;
  final Rect screen;
  _Pointer(this.cursor, this.screen) : super(repaint: cursor);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Offset(cursor.x, cursor.y);
    // until the device's mouse moves, its place is not known (the engine starts at the corner)
    if (!screen.contains(p) || (p.dx <= screen.left + 1 && p.dy <= screen.top + 1)) return;
    final k = size.width / screen.width;
    final o = Offset((p.dx - screen.left) * k, (p.dy - screen.top) * k);
    final s = math.max(10.0, 20 * k);
    final path = Path()
      ..moveTo(o.dx, o.dy)
      ..lineTo(o.dx, o.dy + s)
      ..lineTo(o.dx + s * .27, o.dy + s * .76)
      ..lineTo(o.dx + s * .7, o.dy + s * .72)
      ..close();
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF2B103B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_Pointer old) => old.cursor != cursor || old.screen != screen;
}

// ---------- dialogs ----------
void kdWallPasswordDialog(KdWallTile tile) {
  final pass = TextEditingController();
  var keep = true, show = false;
  gFFI.dialogManager.show((setState, close, context) {
    submit() {
      final v = pass.text.trim();
      if (v.isEmpty) return;
      close();
      tile.login(v, keep);
    }

    return CustomAlertDialog(
      title: Text(kdT('كلمة سر ${kdWallName(tile.id)}', 'Password of ${kdWallName(tile.id)}')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: pass,
            autofocus: true,
            obscureText: !show,
            decoration: InputDecoration(
                labelText: translate('Password'),
                suffixIcon: IconButton(
                    tooltip: show ? kdT('إخفاء', 'Hide') : kdT('إظهار', 'Show'),
                    icon: Icon(show ? Icons.visibility_off : Icons.visibility, size: 18),
                    onPressed: () => setState(() => show = !show)))),
        const SizedBox(height: 8),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(kdT('تذكّرها على هذا الكمبيوتر، ليفتح وحده كل مرة', 'Remember it on this computer, so it opens by itself')),
            value: keep,
            onChanged: (v) => setState(() => keep = v == true)),
      ]),
      actions: [
        dialogButton('Cancel', onPressed: close, isOutline: true),
        dialogButton('OK', onPressed: submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

void kdWallAddDialog() {
  final wall = KdWall.one;
  final typed = TextEditingController();
  final chosen = <String>{};
  final here = {for (final t in wall.tiles) t.id};
  final peers = [for (final e in kdWallKnown().entries) if (!here.contains(e.key)) e];
  gFFI.dialogManager.show((setState, close, context) {
    final c = KdColors.of(context);
    final room = kKdWallMax - wall.tiles.length;
    final id = typed.text.replaceAll(RegExp(r'\s'), '');
    final all = {...chosen, if (RegExp(r'^\d{6,}$').hasMatch(id)) id};
    submit() {
      if (all.isEmpty || all.length > room) return;
      close();
      wall.add(all);
    }

    return CustomAlertDialog(
      title: Text(kdT('إضافة أجهزة إلى غرفة المتابعة', 'Add devices to the monitoring room')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: typed,
            autofocus: true,
            textDirection: TextDirection.ltr,
            textAlign: kdIsAr() ? TextAlign.right : TextAlign.left,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d ]'))],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: kdT('معرّف جهاز', 'Device ID'))),
        if (peers.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(kdT('أو اختر من أجهزتك', 'Or choose from your devices'), style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in peers)
                  FilterChip(
                      label: Text(p.value),
                      tooltip: formatID(p.key),
                      selected: chosen.contains(p.key),
                      onSelected: (v) => setState(() => v ? chosen.add(p.key) : chosen.remove(p.key))),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
            all.length > room
                ? kdT('الغرفة تتسع لـ $kKdWallMax جهازاً. المتبقي: $room', 'The room holds $kKdWallMax devices. Left: $room')
                : kdT('أبلغ أصحاب الأجهزة قبل متابعتها.', 'Tell the owners before you watch their devices.'),
            style: TextStyle(fontSize: 12.5, color: c.muted, height: 1.5)),
      ]),
      actions: [
        dialogButton('Cancel', onPressed: close, isOutline: true),
        dialogButton(all.isEmpty ? kdT('إضافة', 'Add') : kdT('إضافة (${all.length})', 'Add (${all.length})'),
            onPressed: all.isEmpty || all.length > room ? null : submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

/// A new group, or a change of [old].
void kdWallGroupDialog([KdWallGroup? old]) {
  final wall = KdWall.one;
  final name = TextEditingController(text: old?.name ?? '');
  final chosen = {...?old?.ids};
  gFFI.dialogManager.show((setState, close, context) {
    final c = KdColors.of(context);
    final n = name.text.trim();
    final taken = wall.groups.any((g) => g != old && g.name == n);
    final ok = n.isNotEmpty && !taken && chosen.isNotEmpty;
    submit() {
      if (!ok) return;
      close();
      wall.saveGroup(n, chosen, old);
    }

    return CustomAlertDialog(
      title: Text(old == null ? kdT('مجموعة جديدة', 'New group') : kdT('تعديل المجموعة', 'Edit the group')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: name,
            autofocus: true,
            maxLength: 30,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: kdT('اسم المجموعة', 'Group name'),
                hintText: kdT('مثال: فروع الرياض', 'For example: Riyadh branches'),
                counterText: '',
                errorText: taken ? kdT('هذا الاسم مستخدم', 'This name is used') : null)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text(kdT('أجهزتها (${chosen.length})', 'Its devices (${chosen.length})'),
                  style: TextStyle(fontSize: 13, color: c.muted))),
          TextButton(
              onPressed: () => setState(() => chosen.length == wall.tiles.length
                  ? chosen.clear()
                  : chosen.addAll([for (final t in wall.tiles) t.id])),
              child: Text(chosen.length == wall.tiles.length ? kdT('إلغاء الكل', 'None') : kdT('تحديد الكل', 'All'))),
        ]),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: SingleChildScrollView(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in wall.tiles)
                FilterChip(
                    label: Text(kdWallName(t.id)),
                    tooltip: formatID(t.id),
                    selected: chosen.contains(t.id),
                    onSelected: (v) => setState(() => v ? chosen.add(t.id) : chosen.remove(t.id))),
            ]),
          ),
        ),
      ]),
      actions: [
        dialogButton('Cancel', onPressed: close, isOutline: true),
        dialogButton(kdT('حفظ', 'Save'), onPressed: ok ? submit : null),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}
