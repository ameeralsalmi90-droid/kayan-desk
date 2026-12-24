// KAYAN VISION: the reading half of ONVIF: identity, clock, channels, streams, archive (Profile G) and device events.
// No call here changes a setting, moves a camera or starts a recording, and nothing scans the network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import 'kv_rtsp.dart' show KvFail;

class KvOnvifException implements Exception {
  final KvFail fail;
  final String detail;
  KvOnvifException(this.fail, [this.detail = '']);
  @override
  String toString() => '${fail.name} $detail';
}

class KvProfile {
  final String token, source, name, codec;
  final int width, height;
  Uri? stream;
  KvProfile(this.token, this.source, this.name, this.codec, this.width, this.height);
}

class KvRecording {
  final String token, source;
  final DateTime? from, to;

  /// null: the device did not say
  final bool? recording;
  KvRecording(this.token, this.source, this.from, this.to, this.recording);
}

class KvDeviceEvent {
  final String topic;
  final DateTime at;
  final Map<String, String> source, data;
  KvDeviceEvent(this.topic, this.at, this.source, this.data);
}

extension _X on XmlNode {
  Iterable<XmlElement> all(String n) => descendants.whereType<XmlElement>().where((e) => e.name.local == n);
  XmlElement? one(String n) => all(n).firstOrNull;
  String? str(String n) => one(n)?.innerText.trim();
}

class KvOnvif {
  static const device = 'http://www.onvif.org/ver10/device/wsdl', media = 'http://www.onvif.org/ver10/media/wsdl';
  static const media2 = 'http://www.onvif.org/ver20/media/wsdl', search = 'http://www.onvif.org/ver10/search/wsdl';
  static const replay = 'http://www.onvif.org/ver10/replay/wsdl', events = 'http://www.onvif.org/ver10/events/wsdl';

  final Uri root;
  final String user, _pass;
  final Duration wait;
  final _http = HttpClient();
  Duration _skew = Duration.zero;
  final services = <String, Uri>{};

  KvOnvif(this.root, this.user, this._pass, {this.wait = const Duration(seconds: 6)}) {
    _http
      ..connectionTimeout = wait
      ..findProxy = ((_) => 'DIRECT');
  }

  void close() => _http.close(force: true);

  /// The password itself never travels: a digest of nonce + time + password does (WS-UsernameToken).
  String _token() {
    final r = Random.secure();
    final nonce = List.generate(16, (_) => r.nextInt(256));
    final at = '${DateTime.now().toUtc().add(_skew).toIso8601String().split('.').first}Z';
    final d = base64.encode(sha1.convert([...nonce, ...utf8.encode(at), ...utf8.encode(_pass)]).bytes);
    const w = 'http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss';
    return '<w:Security xmlns:w="$w-wssecurity-secext-1.0.xsd" xmlns:u="$w-wssecurity-utility-1.0.xsd" s:mustUnderstand="1"><w:UsernameToken>'
        '<w:Username>${const HtmlEscape().convert(user)}</w:Username><w:Password Type="$w-username-token-profile-1.0#PasswordDigest">$d</w:Password>'
        '<w:Nonce EncodingType="$w-soap-message-security-1.0#Base64Binary">${base64.encode(nonce)}</w:Nonce><u:Created>$at</u:Created></w:UsernameToken></w:Security>';
  }

  Future<XmlDocument> _ask(Uri to, String body, {bool login = true, String head = '', Duration? wait}) async {
    if (to.host != root.host) throw KvOnvifException(KvFail.notAllowed, 'other host');
    try {
      final q = await _http.postUrl(to);
      q.followRedirects = false;
      q.headers.set('Content-Type', 'application/soap+xml; charset=utf-8');
      q.add(utf8.encode('<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">'
          '<s:Header>${login ? _token() : ''}$head</s:Header><s:Body>$body</s:Body></s:Envelope>'));
      final r = await q.close().timeout(wait ?? this.wait);
      final t = await utf8.decodeStream(r).timeout(this.wait);
      if (r.statusCode == 401) throw KvOnvifException(KvFail.denied);
      final x = XmlDocument.parse(t);
      final f = x.one('Fault');
      if (f != null) {
        final why = f.innerText;
        throw KvOnvifException(
            RegExp('NotAuthorized|not authorized|FailedAuthentication', caseSensitive: false).hasMatch('$why ${f.toXmlString()}')
                ? KvFail.denied
                : RegExp('NotSupported|NotImplemented|OptionalActionNotImplemented', caseSensitive: false).hasMatch(f.toXmlString())
                    ? KvFail.unsupported
                    : KvFail.protocol,
            why.trim().replaceAll(RegExp(r'\s+'), ' '));
      }
      return x;
    } on KvOnvifException {
      rethrow;
    } on TimeoutException {
      throw KvOnvifException(KvFail.silent);
    } on XmlException {
      throw KvOnvifException(KvFail.protocol, 'not ONVIF');
    } on IOException {
      throw KvOnvifException(KvFail.unreachable);
    }
  }

  /// The device clock minus ours. Asked first and without a login: the login itself depends on it.
  Future<Duration> clock() async {
    final a = DateTime.now().toUtc();
    final x = await _ask(root, '<GetSystemDateAndTime xmlns="$device"/>', login: false);
    final b = DateTime.now().toUtc();
    final u = x.one('UTCDateTime');
    if (u == null) throw KvOnvifException(KvFail.protocol, 'no time');
    int n(String k) => int.parse(u.str(k)!);
    final t = DateTime.utc(n('Year'), n('Month'), n('Day'), n('Hour'), n('Minute'), n('Second'));
    // the answer has whole seconds: half a second is the middle of what it can mean
    return _skew = t.add(const Duration(milliseconds: 500)).difference(a.add(b.difference(a) ~/ 2));
  }

  Future<Map<String, String>> identity() async {
    final x = await _ask(root, '<GetDeviceInformation xmlns="$device"/>');
    return {'maker': x.str('Manufacturer') ?? '', 'model': x.str('Model') ?? '', 'firmware': x.str('FirmwareVersion') ?? ''};
  }

  Future<void> discover() async {
    final x = await _ask(root, '<GetServices xmlns="$device"><IncludeCapability>false</IncludeCapability></GetServices>');
    for (final s in x.all('Service')) {
      final n = s.str('Namespace'), a = Uri.tryParse(s.str('XAddr') ?? '');
      if (n != null && a != null) services[n] = root.replace(path: a.path, query: a.hasQuery ? a.query : null);
    }
  }

  Future<List<KvProfile>> profiles() async {
    final v2 = services[media2];
    final to = v2 ?? services[media] ?? root;
    final x = v2 != null
        ? await _ask(to, '<GetProfiles xmlns="$media2"><Type>All</Type></GetProfiles>')
        : await _ask(to, '<GetProfiles xmlns="$media"/>');
    return [
      for (final p in x.all('Profiles'))
        KvProfile(
            p.getAttribute('token') ?? '',
            p.str('SourceToken') ?? '',
            p.getElement('Name', namespace: '*')?.innerText ?? p.str('Name') ?? '',
            ((v2 != null ? p.one('VideoEncoder') : p.one('VideoEncoderConfiguration'))?.str('Encoding') ?? '').toUpperCase(),
            int.tryParse(p.one('Resolution')?.str('Width') ?? '') ?? 0,
            int.tryParse(p.one('Resolution')?.str('Height') ?? '') ?? 0),
    ];
  }

  Uri _same(String? s) {
    final u = Uri.tryParse(s ?? '');
    if (u == null || u.scheme != 'rtsp') throw KvOnvifException(KvFail.protocol, 'no stream address');
    // recorders behind a router often answer with their inner address: only the port and the path are taken
    return Uri(scheme: 'rtsp', host: root.host, port: u.hasPort ? u.port : 554, path: u.path, query: u.hasQuery ? u.query : null);
  }

  Future<Uri> stream(KvProfile p) async {
    final v2 = services[media2];
    final x = v2 != null
        ? await _ask(v2, '<GetStreamUri xmlns="$media2"><Protocol>RTSP</Protocol><ProfileToken>${p.token}</ProfileToken></GetStreamUri>')
        : await _ask(services[media] ?? root,
            '<GetStreamUri xmlns="$media"><StreamSetup><Stream xmlns="http://www.onvif.org/ver10/schema">RTP-Unicast</Stream><Transport xmlns="http://www.onvif.org/ver10/schema"><Protocol>RTSP</Protocol></Transport></StreamSetup><ProfileToken>${p.token}</ProfileToken></GetStreamUri>');
    return p.stream = _same(x.str('Uri'));
  }

  Future<List<KvRecording>> recordings() async {
    final to = services[search];
    if (to == null) throw KvOnvifException(KvFail.unsupported, 'no search service');
    final f = await _ask(to, '<FindRecordings xmlns="$search"><Scope/><KeepAliveTime>PT30S</KeepAliveTime></FindRecordings>');
    final t = f.str('SearchToken');
    final out = <KvRecording>[];
    for (var i = 0; i < 20; i++) {
      final x = await _ask(to, '<GetRecordingSearchResults xmlns="$search"><SearchToken>$t</SearchToken><WaitTime>PT2S</WaitTime></GetRecordingSearchResults>');
      for (final r in x.all('RecordingInformation')) {
        final st = r.str('RecordingStatus');
        out.add(KvRecording(r.str('RecordingToken') ?? '', r.one('Source')?.str('SourceId') ?? '', DateTime.tryParse(r.str('EarliestRecording') ?? '')?.toUtc(),
            DateTime.tryParse(r.str('LatestRecording') ?? '')?.toUtc(), st == null || st == 'Unknown' ? null : st == 'Recording'));
      }
      if (x.str('SearchState') != 'Searching') break;
    }
    return out;
  }

  Future<Uri> replayUri(String recording) async {
    final to = services[replay];
    if (to == null) throw KvOnvifException(KvFail.unsupported, 'no replay service');
    final x = await _ask(to,
        '<GetReplayUri xmlns="$replay"><StreamSetup><Stream xmlns="http://www.onvif.org/ver10/schema">RTP-Unicast</Stream><Transport xmlns="http://www.onvif.org/ver10/schema"><Protocol>RTSP</Protocol></Transport></StreamSetup><RecordingToken>$recording</RecordingToken></GetReplayUri>');
    return _same(x.str('Uri'));
  }

  Future<Uri> subscribe() async {
    final to = services[events];
    if (to == null) throw KvOnvifException(KvFail.unsupported, 'no event service');
    final x = await _ask(to, '<CreatePullPointSubscription xmlns="$events"><InitialTerminationTime>PT60S</InitialTerminationTime></CreatePullPointSubscription>');
    final a = Uri.parse(x.str('Address') ?? '');
    return root.replace(path: a.path, query: a.hasQuery ? a.query : null);
  }

  Future<List<KvDeviceEvent>> pull(Uri at, {int seconds = 2}) async {
    final x = await _ask(at, '<PullMessages xmlns="$events"><Timeout>PT${seconds}S</Timeout><MessageLimit>50</MessageLimit></PullMessages>',
        wait: wait + Duration(seconds: seconds));
    Map<String, String> items(XmlElement? e) =>
        {for (final i in e?.all('SimpleItem') ?? <XmlElement>[]) i.getAttribute('Name') ?? '': i.getAttribute('Value') ?? ''};
    return [
      for (final m in x.all('NotificationMessage'))
        KvDeviceEvent(
            (m.str('Topic') ?? '').split('/').map((p) => p.split(':').last).join('/'),
            DateTime.tryParse(m.all('Message').where((e) => e.getAttribute('UtcTime') != null).firstOrNull?.getAttribute('UtcTime') ?? '')?.toUtc() ??
                DateTime.now().toUtc(),
            items(m.one('Source')),
            items(m.one('Data'))),
    ];
  }
}
