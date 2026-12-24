// KAYAN DESK home screen (technician edition). Called at the end of patch.js; same exact-match rules.
// The previous home stays in the program: Settings > General > "Previous home design" (allow-kd-classic-ui).
'use strict';
const fs = require('fs');
module.exports = function ({ edit, rep, repRe }) {
  const part = f => fs.readFileSync('kayan/home/' + f, 'utf8').replace(/\r\n/g, '\n');
  const L = 'flutter/lib/';
  const imp = "import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';\n";
  fs.writeFileSync(L + 'desktop/pages/kd_home_ui.dart', part('kd_home_ui.dart'));
  for (const f of ['kd_wall_ui', 'kd_vision_ui', 'kd_vision_more', 'kd_plans_ui', 'kd_people_ui']) fs.writeFileSync(L + `desktop/pages/${f}.dart`, part(f + '.dart'));
  for (const d of ['vision', 'plans']) {
    fs.mkdirSync(L + 'kayan/' + d, { recursive: true });
    for (const f of fs.readdirSync('kayan/' + d)) fs.writeFileSync(L + `kayan/${d}/${f}`, fs.readFileSync(`kayan/${d}/${f}`, 'utf8').replace(/\r\n/g, '\n'));
  }

  // ----- title bar -----
  edit(L + 'desktop/widgets/tabbar_widget.dart', s => {
    s = rep(s, "import 'dart:async';\n", "import 'dart:async';\n" + imp);
    return rep(s, `    return Column(children: [
      Obx(() {
        if (stateGlobal.showTabBar.isTrue &&`, `    if (tabType == DesktopTabType.main && kdNewUi() && !isMacOS && !kUseCompatibleUiMode) {
      return Column(children: [
        Obx(() => stateGlobal.showTabBar.isTrue ? KdTopBar(controller: controller) : const Offstage()),
        Expanded(child: _buildPageView()),
      ]);
    }
    return Column(children: [
      Obx(() {
        if (stateGlobal.showTabBar.isTrue &&`);
  });

  // ----- home page: same state, timers and notices; new frame -----
  edit(L + 'desktop/pages/desktop_home_page.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';\n", "import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';\n" + imp);
    s = rep(s, `    final isIncomingOnly = bind.isIncomingOnly();
    return _buildBlock(
        child: Row(`, `    final isIncomingOnly = bind.isIncomingOnly();
    if (kdNewUi()) {
      return _buildBlock(
          child: KdHomeShell(
        page: const ConnectionPage(),
        notices: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!bind.isOutgoingOnly()) buildPresetPasswordWarning(),
          if (bind.isCustomClient()) loadPowered(context),
          Obx(() => buildHelpCards(stateGlobal.updateUrl.value)),
        ]),
      ));
    }
    return _buildBlock(
        child: Row(`);
    return rep(s, `          isCardClosed = true;
        });
      }
    }

    return Stack(
      children: [
        Container(
          margin: EdgeInsets.fromLTRB(`, `          isCardClosed = true;
        });
      }
    }

    if (kdNewUi()) {
      return kdNoticeStrip(context, title, content, btnText, onPressed,
          help: help,
          onHelp: link == null ? null : () => launchUrl(Uri.parse(link)),
          onClose: closeButton == true ? closeCard : null);
    }
    return Stack(
      children: [
        Container(
          margin: EdgeInsets.fromLTRB(`);
  });

  // ----- connection page: one ID field and one menu, shared by both designs -----
  edit(L + 'desktop/pages/connection_page.dart', s => {
    s = rep(s, "import 'package:flutter/material.dart';\n", "import 'package:flutter/material.dart';\nimport 'package:flutter/services.dart';\n" + imp);
    const cut = (from, to) => {
      const a = s.indexOf(from), b = s.indexOf(to, a);
      if (a < 0 || b < 0 || s.indexOf(from, a + 1) >= 0) throw new Error('connection anchors: ' + from.slice(0, 50));
      return [a, b];
    };
    let [a, b] = cut('RawAutocomplete<Peer>(\n', '),\n              ],\n            ),\n            Padding(\n              padding: const EdgeInsets.only(top: 13.0)');
    let field = s.slice(a, b);
    s = s.slice(0, a) + '_kdIdField(context)' + s.slice(b);
    field = rep(field, `                          style: const TextStyle(
                            fontFamily: 'WorkSans',
                            fontSize: 22,
                            height: 1.4,
                          ),`, `                          textDirection: kdNewUi() ? TextDirection.ltr : null,
                          textAlign: kdNewUi() && kdIsAr() ? TextAlign.right : TextAlign.start,
                          style: kdNewUi()
                              ? TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w500, color: KdColors.of(context).ink)
                              : const TextStyle(
                            fontFamily: 'WorkSans',
                            fontSize: 22,
                            height: 1.4,
                          ),`);
    field = rep(field, `                          decoration: InputDecoration(
                              filled: false,`, `                          decoration: kdNewUi()
                              ? InputDecoration(
                                  filled: false,
                                  isDense: true,
                                  counterText: '',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  hintText: _idInputFocused.value ? null : kdT('أدخل معرّف الجهاز', 'Enter the device ID'),
                                  hintTextDirection: kdIsAr() ? TextDirection.rtl : TextDirection.ltr,
                                  hintStyle: TextStyle(fontSize: 17, height: 1.3, color: KdColors.of(context).muted),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8))
                              : InputDecoration(
                              filled: false,`);
    field = rep(field, `                            onConnect();
`, `                            kdNewUi() ? _kdConnect() : onConnect();
`);
    field = rep(field, 'alignment: Alignment.topLeft,', 'alignment: AlignmentDirectional.topStart,');
    // the arrow menu's entries
    [a, b] = cut(`                                  items: [
                                    (
                                      'Transfer file',`, `,
                                  elevation: 8,`);
    const items = s.slice(a, b).replace(/^\s*items: /, '');
    s = s.slice(0, a) + '                                  items: _kdMoreItems(context)' + s.slice(b);
    s = rep(s, `  Widget build(BuildContext context) {
    final isOutgoingOnly = bind.isOutgoingOnly();
    return Column(`, `  Widget build(BuildContext context) {
    if (kdNewUi()) return _kdBuild(context);
    final isOutgoingOnly = bind.isOutgoingOnly();
    return Column(`);
    return rep(s, `  MenuEntrySubMenu<String> _requestApprovalMenu(BuildContext context) {`,
      '  Widget _kdIdField(BuildContext context) => ' + field + ';\n\n' +
      '  List<mod_menu.PopupMenuEntry<String>> _kdMoreItems(BuildContext context) => ' + items + ';\n\n' +
      part('connection.dart.part') +
      `  MenuEntrySubMenu<String> _requestApprovalMenu(BuildContext context) {`);
  });

  // ----- devices panel -----
  edit(L + 'common/widgets/peer_tab_page.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';\n", "import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';\n" + imp);
    s = rep(s, `              : PeerUiType.list;
    }
    hideAbTagsPanel.value =`, `              : PeerUiType.list;
    } else if (kdNewUi()) {
      peerCardUiType.value = PeerUiType.list; // the list is the start view; a saved choice wins
    }
    hideAbTagsPanel.value =`);
    s = rep(s, 'await bind.mainStoreFav(favs: favs);', 'await kdStoreFav(favs);', 2);
    s = rep(s, '                  await bind.mainRemovePeer(id: p.id);\n', '                  await bind.mainRemovePeer(id: p.id);\n                  await kdForgetLast(p.id);\n');
    return rep(s, `  Widget build(BuildContext context) {
    final model = Provider.of<PeerTabModel>(context);
    Widget selectionWrap(Widget widget) {`, `  void initState() {
    super.initState();
    _kdInit();
    kdListMenu = _kdListMenu;
  }

  @override
  void dispose() {
    _kdTopWatch?.dispose();
    super.dispose();
  }

${part('peer_tab.dart.part')}  @override
  Widget build(BuildContext context) {
    if (kdNewUi()) return _kdBuild(context);
    final model = Provider.of<PeerTabModel>(context);
    Widget selectionWrap(Widget widget) {`);
  });
  edit(L + 'common/widgets/peers_view.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/consts.dart';\n", "import 'package:flutter_hbb/consts.dart';\n" + imp);
    s = rep(s, `          gFFI.peerTabModel.setCurrentTabCachedPeers([]);
          return Center(`, `          gFFI.peerTabModel.setCurrentTabCachedPeers([]);
          if (kdNewUi()) {
            final event = widget.peers.loadEvent;
            if ((event == LoadEvent.recent || event == LoadEvent.favorite) && kdStillLoading(event)) {
              return const Center(child: CircularProgressIndicator(strokeWidth: 3));
            }
            return KdEmpty(
                icon: event == LoadEvent.favorite ? KdIcons.star : (event == LoadEvent.recent ? KdIcons.history : KdIcons.book),
                text: translate(_emptyMessages[event] ?? 'Empty'));
          }
          return Center(`);
    s = rep(s, `                      ? Container(height: 45, child: visibilityChild)`,
      `                      ? (kdNewUi() ? visibilityChild : Container(height: 45, child: visibilityChild))`);
    s = rep(s, `            final Widget child = Obx(() => stateGlobal.isPortrait.isTrue`, `            if (kdNewUi() && peers.isEmpty && peerSearchText.value.trim().isNotEmpty) {
              return KdEmpty(
                  icon: KdIcons.search,
                  text: kdT('لا يوجد جهاز يطابق بحثك', 'No device matches your search'),
                  action: kdT('مسح البحث', 'Clear search'),
                  onAction: () {
                    peerSearchTextController.clear();
                    peerSearchText.value = '';
                  });
            }
            final Widget child = Obx(() => kdNewUi() && peerCardUiType.value == PeerUiType.list
                ? Column(children: [
                    KdListHeader(onMenu: (context) => kdListMenu?.call(context)),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => ListView.builder(
                          key: PageStorageKey('kd-\${kdTop.value}-\${widget.peers.name}'),
                          controller: _scrollController,
                          itemExtent: KdColumns(box.maxWidth).rowHeight,
                          itemCount: peers.length,
                          itemBuilder: (context, index) => buildOnePeer(peers[index], false),
                        ),
                      ),
                    ),
                  ])
                : stateGlobal.isPortrait.isTrue`);
    s = rep(s, `    searchText = searchText.toLowerCase();
    final matches = await Future.wait(
        peers.map((peer) => matchPeer(searchText, peer, widget.peerTabIndex)));`, `    searchText = searchText.toLowerCase();
    final matches = await Future.wait(
        peers.map((peer) => matchPeer(searchText, peer, widget.peerTabIndex)));
    // "123 456" finds 123456: the spaces that group an ID do not count
    final digits = searchText.replaceAll(RegExp(r'\\s'), '');
    if (digits != searchText && int.tryParse(digits) != null) {
      for (var i = 0; i < peers.length; i++) {
        matches[i] = matches[i] || peers[i].id.contains(digits);
      }
    }`);
    return s + `
/// The options menu of the list header; the devices panel owns it.
void Function(BuildContext context)? kdListMenu;
`;
  });
  edit(L + 'common/widgets/peers_view.dart', s => {
    // connected devices first, and every device of a list is asked about, not only the rows in sight
    s = rep(s, `    searchText = searchText.trim();
    if (searchText.isEmpty) {
      return peers;
    }`, `    if (kdNewUi()) peers = kdOnlineFirst(peers, widget.peers.name);

    searchText = searchText.trim();
    if (searchText.isEmpty) {
      return peers;
    }`);
    s = rep(s, `    } else {
      _curPeers.remove(peerId);
    }`, `    } else if (!kdNewUi() || !kdOnlineTop() || widget.peers.peers.length > 200) {
      _curPeers.remove(peerId);
    }`);
    s = rep(s, `    _exit = true;
    super.dispose();`, `    _exit = true;
    if (kdListResort == _kdResort) kdListResort = null;
    super.dispose();`);
    s = rep(s, `  @override
  void onWindowFocus() {`, `  void _kdResort() {
    kdOrderWaits = false;
    if (mounted) setState(() {});
  }

  @override
  void onWindowFocus() {`);
    s = rep(s, `          return _buildPeersView(peers);`, `          if (!kdNewUi()) return _buildPeersView(peers);
          kdListResort = _kdResort;
          return MouseRegion(
              onEnter: (_) => kdListHover = true,
              onExit: (_) {
                kdListHover = false;
                if (kdOrderWaits) _kdResort();
              },
              child: _buildPeersView(peers));`);
    return s + `
/// Sorts the list in sight again.
void Function()? kdListResort;
`;
  });
  edit(L + 'common/widgets/peer_card.dart', s => {
    s = rep(s, "              await bind.mainRemovePeer(id: id);\n", "              await bind.mainRemovePeer(id: id);\n              await kdForgetLast(id);\n");
    s = rep(s, "import 'package:flutter_hbb/consts.dart';\n", "import 'package:flutter_hbb/consts.dart';\n" + imp + "import 'package:flutter_svg/flutter_svg.dart';\n");
    s = rep(s, 'await bind.mainStoreFav(favs: favs);', 'await kdStoreFav(favs);', 3);
    s = rep(s, `    super.build(context);
    return Obx(() =>
        stateGlobal.isPortrait.isTrue`, `    super.build(context);
    if (kdNewUi() && widget.peer.id.isNotEmpty) {
      return Obx(() => peerCardUiType.value == PeerUiType.list ? _kdRow(context, widget.peer) : _buildLandscape());
    }
    return Obx(() =>
        stateGlobal.isPortrait.isTrue`);
    s = rep(s, '  bool get wantKeepAlive => true;', '  bool get wantKeepAlive => !kdNewUi(); // rows are cheap: long lists stay light');
    return rep(s, '  Widget gestureDetector({required Widget child}) {', part('peer_row.dart.part') + '  Widget gestureDetector({required Widget child}) {');
  });

  // ----- device status: remember which devices the server has answered about -----
  edit(L + 'models/peer_model.dart', s => {
    s = rep(s, "import 'package:flutter/foundation.dart';\n", "import 'package:flutter/foundation.dart';\n" + imp);
    s = rep(s, `  void _updateOnlineState(Map<String, dynamic> evt) {
    int changedCount = 0;
`, `  void _updateOnlineState(Map<String, dynamic> evt) {
    int changedCount = 0;
    if (kdNoteStatus(evt)) changedCount++;
`);
    return repRe(s, /(  void _updatePeers\(Map<String, dynamic> evt\) \{\n)/, `$1    kdLoaded.add(loadEvent);
    kdLastCache.clear();
`);
  });

  // ----- view only from the start, and the time of the last connection -----
  edit(L + 'common.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';\n", "import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';\nimport 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';\n");
    s = rep(s, `    String? password,
    String? connToken,
    bool? isSharedPassword,
    String loginMethod = ''}) async {
  if (id == '') return;`, `    String? password,
    String? connToken,
    bool? isSharedPassword,
    bool kdViewOnly = false,
    String loginMethod = ''}) async {
  if (id == '') return;`);
    s = rep(s, `        isRDP: isRDP,
        password: password,
        isSharedPassword: isSharedPassword,
        forceRelay: forceRelay,
      );
    } else {`, `        isRDP: isRDP,
        password: password,
        isSharedPassword: isSharedPassword,
        forceRelay: forceRelay,
        kdViewOnly: kdViewOnly,
      );
    } else {`);
    s = rep(s, `    bool? isSharedPassword,
    String loginMethod = ''}) async {
  if (isFileTransfer) {`, `    bool? isSharedPassword,
    bool kdViewOnly = false,
    String loginMethod = ''}) async {
  // a screen of the monitoring room steps aside first: two sessions must not change one device's settings
  await KdWall.yieldTo(id);
  // an open control session would only be brought to the front, with control: say so instead
  if (kdViewOnly && bind.peerGetSessionsCount(id: id, connType: ConnType.defaultConn.index) > 0) {
    showToast(kdIsAr()
        ? 'توجد جلسة مفتوحة لهذا الجهاز. أغلقها ثم اختر المشاهدة.'
        : 'A session to this device is open. Close it, then choose view only.');
    return;
  }
  if (isFileTransfer) {`);
    return rep(s, `    await rustDeskWinManager.newRemoteDesktop(id,
        loginMethod: loginMethod,`, `    await rustDeskWinManager.newRemoteDesktop(id,
        kdViewOnly: kdViewOnly,
        loginMethod: loginMethod,`);
  });
  // the monitoring room can have a window of its own
  edit(L + 'consts.dart', s => rep(s, 'const String kAppTypeDesktopTerminal = "terminal";\n', 'const String kAppTypeDesktopTerminal = "terminal";\nconst String kAppTypeKdWall = "kd wall";\n'));
  edit(L + 'common.dart', s => rep(s, "  cm,\n  portForward,\n}", "  cm,\n  portForward,\n  kdWall,\n}"));
  edit(L + 'main.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';\n", "import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';\nimport 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';\n");
    s = rep(s, `          kAppTypeDesktopTerminal,
        );
`, `          kAppTypeDesktopTerminal,
        );
        break;
      case WindowType.KdWall:
        desktopType = DesktopType.kdWall;
        runMultiWindow(argument, kAppTypeKdWall);
        break;
`);
    s = rep(s, `      widget = DesktopTerminalScreen(
        params: argument,
      );
      break;
`, `      widget = DesktopTerminalScreen(
        params: argument,
      );
      break;
    case kAppTypeKdWall:
      widget = KdWallWindow(params: argument);
      break;
`);
    return rep(s, `      await restoreWindowPosition(WindowType.Terminal, windowId: kWindowId!);
      break;
`, `      await restoreWindowPosition(WindowType.Terminal, windowId: kWindowId!);
      break;
    case kAppTypeKdWall:
      await restoreWindowPosition(WindowType.KdWall, windowId: kWindowId!);
      break;
`);
  });
  edit(L + 'desktop/pages/desktop_home_page.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/consts.dart';\n", "import 'package:flutter_hbb/consts.dart';\nimport 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';\n");
    return rep(s, `      } else if (call.method == kWindowEventRemoteWindowCoords) {`, `      } else if (call.method.startsWith('kd_wall_')) {
        return await KdWall.one.fromWindow(call.method, call.arguments);
      } else if (call.method == kWindowEventRemoteWindowCoords) {`);
  });
  edit(L + 'utils/multi_window_manager.dart', s => {
    s = rep(s, "  Terminal,\n  Unknown\n", "  Terminal,\n  KdWall,\n  Unknown\n");
    s = rep(s, "        return WindowType.Terminal;\n      default:", "        return WindowType.Terminal;\n      case 6:\n        return WindowType.KdWall;\n      default:");
    s = rep(s, "  final List<int> _terminalWindows = List.empty(growable: true);\n", `  final List<int> _terminalWindows = List.empty(growable: true);
  final List<int> _kdWallWindows = List.empty(growable: true);

  /// The monitoring room's window: made once, then hidden and shown again like the others.
  Future<int> kdOpenWall(String msg, String title) async {
    if (_kdWallWindows.isNotEmpty) {
      final id = _kdWallWindows.first;
      await DesktopMultiWindow.invokeMethod(id, 'kd_wall_show', msg);
      final w = WindowController.fromWindowId(id);
      await w.show();
      await w.focus();
      await registerActiveWindow(id);
      return id;
    }
    final w = await DesktopMultiWindow.createWindow(msg);
    if (isWindows) w.setInitBackgroundColor(Colors.black);
    w
      ..setFrame(const Offset(0, 0) & const Size(1280, 760))
      ..center()
      ..setTitle(title);
    if (isMacOS) Future.microtask(() => w.show());
    _kdWallWindows.add(w.windowId);
    await registerActiveWindow(w.windowId);
    return w.windowId;
  }
`);
    s = rep(s, "      case WindowType.Terminal:\n        return _terminalWindows;\n", "      case WindowType.Terminal:\n        return _terminalWindows;\n      case WindowType.KdWall:\n        return _kdWallWindows;\n");
    s = rep(s, "        _terminalWindows.clear();\n", "        _terminalWindows.clear();\n        break;\n      case WindowType.KdWall:\n        _kdWallWindows.clear();\n        break;\n");
    s = rep(s, `    String? connToken,
  }) async {
    var params = {
      "type": type.index,
      "id": remoteId,
      "password": password,
      "forceRelay": forceRelay
    };`, `    String? connToken,
    bool kdViewOnly = false,
  }) async {
    var params = {
      "type": type.index,
      "id": remoteId,
      "password": password,
      "forceRelay": forceRelay
    };
    if (kdViewOnly) {
      params['kdViewOnly'] = true;
    }`);
    s = rep(s, `  Future<MultiWindowCallResult> newRemoteDesktop(
    String remoteId, {`, `  Future<MultiWindowCallResult> newRemoteDesktop(
    String remoteId, {
    bool kdViewOnly = false,`);
    return rep(s, `      _remoteDesktopWindows,
      password: password,`, `      _remoteDesktopWindows,
      kdViewOnly: kdViewOnly,
      password: password,`);
  });
  edit(L + 'desktop/pages/remote_tab_page.dart', s => {
    s = rep(s, `          isSharedPassword: params['isSharedPassword'],
`, `          isSharedPassword: params['isSharedPassword'],
          kdViewOnly: params['kdViewOnly'] == true,
`);
    return rep(s, `          isSharedPassword: args['isSharedPassword'],
`, `          isSharedPassword: args['isSharedPassword'],
          kdViewOnly: args['kdViewOnly'] == true,
`);
  });
  edit(L + 'desktop/pages/remote_page.dart', s => {
    s = rep(s, `    this.isSharedPassword,
  }) : super(key: key) {`, `    this.isSharedPassword,
    this.kdViewOnly = false,
  }) : super(key: key) {`);
    s = rep(s, `  final bool? isSharedPassword;
`, `  final bool? isSharedPassword;
  final bool kdViewOnly;
`);
    return rep(s, `      isSharedPassword: widget.isSharedPassword,
      switchUuid: widget.switchUuid,`, `      isSharedPassword: widget.isSharedPassword,
      kdViewOnly: widget.kdViewOnly,
      switchUuid: widget.switchUuid,`);
  });
  // the monitoring room never sends anything to a watched device, not even the first mouse position
  edit(L + 'models/input_model.dart', s => rep(s, "  Future<void> moveMouse(double x, double y) async {\n", "  Future<void> moveMouse(double x, double y) async {\n    if (parent.target?.kdWall != null) return;\n"));
  edit(L + 'models/model.dart', s => {
    s = rep(s, `    int? display,
    List<int>? displays,
    String loginMethod = '',
  }) {
    closed = false;`, `    int? display,
    List<int>? displays,
    String loginMethod = '',
    bool kdViewOnly = false,
  }) {
    closed = false;`);
    s = rep(s, `      stream = bind.sessionStart(sessionId: sessionId, id: id);`, `      startNow() => bind.sessionStart(sessionId: sessionId, id: id);
      stream = (isNewPeer && connType == ConnType.defaultConn
              ? kdViewOnlyStart(this, sessionId, id, kdViewOnly, startNow)
              : null) ??
          startNow();`);
    s = rep(s, `    // Recent peer is updated by handle_peer_info(ui_session_interface.rs) --> handle_peer_info(client.rs) --> save_config(client.rs)
    bind.mainLoadRecentPeers();
`, `    // Recent peer is updated by handle_peer_info(ui_session_interface.rs) --> handle_peer_info(client.rs) --> save_config(client.rs)
    bind.mainLoadRecentPeers();
    if (!isCache) {
      // KAYAN DESK: when this device was last reached, for the "last connection" column
      bind
          .setLocalFlutterOption(
              k: 'kd-last:\${peerId.replaceFirst(RegExp(r'[\\\\/]r\$'), '')}', v: DateTime.now().millisecondsSinceEpoch.toString())
          .then((_) => bind.mainLoadRecentPeers())
          .catchError((e) => debugPrint('kd-last: \$e'));
    }
`);
    // ----- monitoring room: a light session object in the main window, whose messages go to its tile -----
    s = rep(s, `  FFI(SessionID? sId) {
`, `  /// KAYAN DESK monitoring room: gets every message of this session first; true = dealt with
  final bool Function(Map<String, dynamic> evt)? kdWall;

  FFI(SessionID? sId, {this.kdWall}) {
`);
    s = rep(s, `    serverModel = ServerModel(WeakReference(this));
`, `    // the global models start timers and listeners of their own: the room shares the program's
    serverModel = kdWall != null ? gFFI.serverModel : ServerModel(WeakReference(this));
`);
    for (const [f, C] of [['userModel', 'UserModel'], ['peerTabModel', 'PeerTabModel'], ['abModel', 'AbModel'], ['groupModel', 'GroupModel']])
      s = rep(s, `    ${f} = ${C}(WeakReference(this));\n`, `    ${f} = kdWall != null ? gFFI.${f} : ${C}(WeakReference(this));\n`);
    s = rep(s, `    shortcutModel = ShortcutModel(WeakReference(this));
`, `    shortcutModel = ShortcutModel(WeakReference(this));
    if (kdWall != null) {
      recentPeersModel = gFFI.recentPeersModel;
      favoritePeersModel = gFFI.favoritePeersModel;
      lanPeersModel = gFFI.lanPeersModel;
      return;
    }
`);
    s = rep(s, `    return (evt) async {
      var name = evt['name'];
      if (name == 'msgbox') {`, `    return (evt) async {
      if (parent.target?.kdWall?.call(evt) == true) return;
      var name = evt['name'];
      if (name == 'msgbox') {`);
    // "use all my displays" would move the main window
    s = rep(s, `    if (!isCache) {
      tryUseAllMyDisplaysForTheRemoteSession(peerId);`, `    if (!isCache && parent.target?.kdWall == null) {
      tryUseAllMyDisplaysForTheRemoteSession(peerId);`);
    return s + part('view_only.dart.part');
  });

  // ----- the way back -----
  edit(L + 'desktop/pages/desktop_setting_page.dart', s => {
    s = rep(s, "import 'package:flutter_hbb/consts.dart';\n", "import 'package:flutter_hbb/consts.dart';\n" + imp);
    return rep(s, `    final children = <Widget>[
      if (!isWeb && isWindows && !incomingOnly)
        _OptionCheckBox(
          context,
          'Enable Unicode input',`, `    final children = <Widget>[
      if (!isWeb && !incomingOnly)
        _OptionCheckBox(
          context,
          kdT('التصميم السابق للشاشة الرئيسية', 'Previous home design'),
          kKdClassicUi,
          isServer: false,
          update: (_) => kdSetClassic(mainGetLocalBoolOptionSync(kKdClassicUi)),
        ),
      if (!isWeb && isWindows && !incomingOnly)
        _OptionCheckBox(
          context,
          'Enable Unicode input',`);
  });
  // the original ID-field test keeps covering the former home; test/kd_accept_test.dart covers this one
  edit('flutter/test/remote_id_autocomplete_test.dart', s => rep(s,
    `  String mainGetLocalOption({required String key, dynamic hint}) => '';`,
    `  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == 'allow-kd-classic-ui' ? 'Y' : '';`));
  // Flutter makes Arabic titles and buttons bold by itself: the theme names the thin weight
  edit('flutter/lib/common.dart', s => {
    const thin = (block) => {
      for (const [k, size] of [['titleLarge', ''], ['titleMedium', ''], ['titleSmall', ''], ['labelLarge', ''], ['labelMedium', ''], ['labelSmall', ''], ['headlineSmall', '']]) {
        const re = new RegExp('\\b' + k + ': TextStyle\\((?:\\n\\s*)?');
        block = re.test(block)
          ? block.replace(new RegExp('(\\b' + k + ': TextStyle\\((?:[^()]|\\([^()]*\\))*?)(,?\\s*\\))'), (m, x, e) => /fontWeight/.test(x) ? m : x + ', fontWeight: FontWeight.w500' + e)
          : block.replace('TextTheme(', 'TextTheme(\n      ' + k + ': TextStyle(fontWeight: FontWeight.w500),');
      }
      return block;
    };
    let n = 0;
    s = s.replace(/textTheme: const TextTheme\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/g, m => (n++, thin(m)));
    if (n !== 2) throw new Error('text themes: ' + n);
    return s;
  });
  // the window opens maximized the first time
  edit('flutter/lib/main.dart', s => {
    s = rep(s, '    await restoreWindowPosition(WindowType.Main);\n', '    await restoreWindowPosition(WindowType.Main);\n    await kdGrowWindowOnce();\n');
    return s.includes('kd_home_ui.dart') ? s : rep(s, "import 'package:flutter_hbb/desktop/pages/install_page.dart';\n", "import 'package:flutter_hbb/desktop/pages/install_page.dart';\n" + imp);
  });
  // cards and tiles: start from the reading side and fill the width
  edit('flutter/lib/common/widgets/peers_view.dart', s => rep(s, `                    : DynamicGridView.builder(`,
    `                    : kdNewUi()
                        ? GridView.builder(
                            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: peerCardUiType.value == PeerUiType.tile ? 262 : 300,
                                mainAxisExtent: peerCardUiType.value == PeerUiType.tile ? 42 : 112,
                                mainAxisSpacing: space,
                                crossAxisSpacing: space),
                            itemCount: peers.length,
                            itemBuilder: (BuildContext context, int index) => buildOnePeer(peers[index], false))
                        : DynamicGridView.builder(`));
  edit('flutter/lib/common/widgets/peer_card.dart', s => {
    s = rep(s, 'padding: EdgeInsets.fromLTRB(0, 4, rightPadding, 4),', 'padding: EdgeInsetsDirectional.fromSTEB(0, 4, rightPadding, 4),');
    return rep(s, 'backgroundColor: online ? Colors.green : kColorWarn)', "backgroundColor: online ? (kdNewUi() ? const Color(0xFF14843D) : Colors.green) : (kdNewUi() ? const Color(0xFF77737D) : kColorWarn))");
  });
  // one palette for every window: the tones of KAYAN ERP (kayan-auth.css); the dark ones are already KAYAN ZATKA's
  const tones = {
    '4F1D63': '3A183F', '6B2A82': '552966', '3B1150': '2B103B', '4A1E60': '45204F', '5A2A70': '6B3580', '4D1863': '3A183F', '2A0A3A': '22092F',
    '241A2B': '2F1B35', 'F4ECF7': 'F8F1F6', 'F7F4F0': 'FBF7FA', 'F3EEE8': 'F5EDF2', 'DDD3C8': 'CDB9C8', 'ECE5DD': 'E6D6E1',
    'D4A24C': 'E2B857', 'ECC477': 'EFD99E', 'B07F2E': 'A8772E',
  };
  const walk = d => fs.readdirSync(d, { withFileTypes: true }).flatMap(e => e.isDirectory() ? walk(d + '/' + e.name) : e.name.endsWith('.dart') ? [d + '/' + e.name] : []);
  let n = 0;
  for (const f of walk('flutter/lib')) {
    const s = fs.readFileSync(f, 'utf8');
    const t = s.replace(/fontFamily: 'WorkSans'/g, "fontFamily: 'KayanArabic'").replace(/0x([0-9A-F]{2})([0-9A-F]{6})\b/gi, (m, a, c) => tones[c.toUpperCase()] ? (n++, '0x' + a + tones[c.toUpperCase()]) : m)
      // Tajawal thin and light: Medium is the heaviest weight; only the name in the logo is heavier
      .replace(/FontWeight\.(w600|w700|w800|w900|bold)\b(?! *\/\* logo)/g, 'FontWeight.w500');
    if (t !== s) fs.writeFileSync(f, t);
  }
  if (n < 40) throw new Error('palette: only ' + n + ' places');
  console.log('KAYAN DESK home applied, palette ' + n);
};
