// RiiG3N: the optional start bitrate (VideoPublishOptions.startBitrateKbps).
import 'package:flutter_test/flutter_test.dart';
import 'package:sdp_transform/sdp_transform.dart' as sdp_transform;

import 'package:livekit_client/src/core/transport.dart';
import 'package:livekit_client/src/options.dart';

const _answer = 'v=0\r\n'
    'o=- 1 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    't=0 0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
    'c=IN IP4 0.0.0.0\r\n'
    'a=mid:0\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'm=video 9 UDP/TLS/RTP/SAVPF 96 98 100 102\r\n'
    'c=IN IP4 0.0.0.0\r\n'
    'a=mid:1\r\n'
    'a=rtpmap:96 VP8/90000\r\n'
    'a=rtpmap:98 H264/90000\r\n'
    'a=fmtp:98 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f\r\n'
    'a=rtpmap:100 H264/90000\r\n'
    'a=fmtp:100 level-asymmetry-allowed=1;packetization-mode=0;profile-level-id=42e01f\r\n'
    'a=rtpmap:102 H264/90000\r\n'
    'a=fmtp:102 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=640c1f\r\n'
    'a=fmtp:96 x-google-max-bitrate=2500\r\n';

TrackBitrateInfo _h264({String? mid = '1', bool riig = true}) {
  final t = TrackBitrateInfo(
      cid: 'cam', transceiver: null, codec: 'h264', maxbr: 1200, startFactor: 1.0, riigStart: riig);
  t.riigMid = mid;
  return t;
}

List<Map> _fmtps(String sdp) {
  final media = (sdp_transform.parse(sdp)['media'] as List).cast<Map>();
  return (media.firstWhere((m) => m['type'] == 'video')['fmtp'] as List).cast<Map>();
}

void main() {
  test('options: startBitrateKbps defaults to null and copyWith keeps it', () {
    const o = VideoPublishOptions();
    expect(o.startBitrateKbps, isNull);
    const p = VideoPublishOptions(startBitrateKbps: 1200);
    expect(p.copyWith(simulcast: false).startBitrateKbps, 1200);
  });

  test('answer: every H264 payload gets x-google-start-bitrate=1200 once; VP8 and audio untouched', () {
    final munged = riigMungeAnswer(_answer, [_h264()]);
    expect(munged, isNotNull);
    final f = _fmtps(munged!);
    for (final p in [98, 100, 102]) {
      final c = '${f.firstWhere((x) => x['payload'] == p)['config']}';
      expect(RegExp('x-google-start-bitrate=1200').allMatches(c).length, 1, reason: 'payload $p');
    }
    expect('${f.firstWhere((x) => x['payload'] == 96)['config']}', isNot(contains('start-bitrate')));
    expect(munged, contains('a=fmtp:111 minptime=10;useinbandfec=1'));
    // Never twice.
    expect(riigMungeAnswer(munged, [_h264()]), isNull);
  });

  test('unchanged when nothing asked for it (byte-identical: null = use the answer as received)', () {
    expect(riigMungeAnswer(_answer, const []), isNull);
    expect(riigMungeAnswer(_answer, [_h264(riig: false)]), isNull, reason: 'the SVC path never munges the answer');
    expect(riigMungeAnswer(_answer, [_h264(mid: null)]), isNull, reason: 'no matching offer section');
    expect(riigMungeAnswer(_answer, [_h264(mid: '7')]), isNull);
    expect(riigMungeAnswer(null, [_h264()]), isNull);
  });

  test('never throws on odd SDP', () {
    expect(riigMungeAnswer('not sdp at all', [_h264()]), isNull);
    expect(riigAddStartBitrate({'rtp': 'x', 'fmtp': 5}, _h264()), isFalse);
    expect(riigAddStartBitrate(<String, dynamic>{}, _h264()), isFalse);
  });

  test('offer mid recorded -> the answer is munged; renegotiation moves the track -> the old mid untouched', () {
    final t = _h264(mid: null);
    final offerMedia = (sdp_transform.parse(_answer)['media'] as List).cast<Map>().firstWhere((m) => m['type'] == 'video');
    riigMungeOfferMedia(offerMedia, t);
    expect(t.riigMid, '1');
    expect(riigMungeAnswer(_answer, [t]), isNotNull);
    // A renegotiation where this track's section is mid 3: the answer's mid 1 is left alone.
    final moved = Map<String, dynamic>.from(offerMedia)..['mid'] = 3;
    riigMungeOfferMedia(moved, t);
    expect(t.riigMid, '3');
    expect(riigMungeAnswer(_answer, [t]), isNull);
  });

  test('offer section: every H264 payload, VP8 untouched (the helper used by createAndSendOffer)', () {
    final media = (sdp_transform.parse(_answer)['media'] as List).cast<Map>().firstWhere((m) => m['type'] == 'video');
    expect(riigAddStartBitrate(media, _h264()), isTrue);
    final f = (media['fmtp'] as List).cast<Map>();
    expect(f.where((x) => '${x['config']}'.contains('x-google-start-bitrate=1200')).length, 3);
  });
}
