// phase 를 키별 고정 필드로 읽는 모델 9종(phase 모델 4종, diff 모델 5종)과
// trigger 경계로 구간을 나누는 모델 2종의 테스트.
//
// JSON 은 백엔드 EEGSerializer 응답 모양을 흉내 낸 것이다. lib/models 만
// import 하므로 VM 에서 돈다:
//   flutter test --no-pub test/phase_models_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnifit_front/models/connectivity2_model.dart';
import 'package:omnifit_front/models/connectivity_model.dart';
import 'package:omnifit_front/models/diff_connectivity2_model.dart';
import 'package:omnifit_front/models/diff_connectivity_model.dart';
import 'package:omnifit_front/models/diff_stage_connectivity_model.dart';
import 'package:omnifit_front/models/diff_stage_topography_model.dart';
import 'package:omnifit_front/models/diff_topography_model.dart';
import 'package:omnifit_front/models/faa_model.dart';
import 'package:omnifit_front/models/multi_color_line_chart_model.dart';
import 'package:omnifit_front/models/phase_defs.dart';
import 'package:omnifit_front/models/sleep_phase_distribution_model.dart';
import 'package:omnifit_front/models/topography_model.dart';

const _bands = ['delta', 'theta', 'alpha', 'sigma', 'beta', 'gamma'];
const _stages = ['wake', 'n1', 'n2', 'n3', 'rem'];

// 계약의 키 목록 (구현의 상수에서 가져오지 않는다).
const _allPhases = [
  'baseline', 'stimulation1', 'recovery1', 'stimulation2', 'recovery2',
  'stimulation3', 'recovery3', 'stimulation4', 'recovery4', 'recovery',
];
const _phases5 = [
  'baseline', 'stimulation1', 'recovery1', 'stimulation2', 'recovery2',
];
const _phases6 = [
  'baseline', 'stimulation1', 'stimulation2',
  'stimulation3', 'stimulation4', 'recovery',
];
const _phases9 = [
  'baseline', 'stimulation1', 'recovery1', 'stimulation2', 'recovery2',
  'stimulation3', 'recovery3', 'stimulation4', 'recovery4',
];

String _url(String owner, String field) => '/media/$owner/$field.png';

/// phase 한 개의 객체 (EEGParameter 의 대역별 그림 3종).
Map<String, dynamic> _phaseObject(String owner) => {
      for (final b in _bands) ...{
        'topography_$b': _url(owner, 'topography_$b'),
        'connectivity_$b': _url(owner, 'connectivity_$b'),
        'connectivity2_$b': _url(owner, 'connectivity2_$b'),
      },
    };

/// diff 한 개의 객체 (EEGDiffParameter: 위 3종 + 수면단계별 그림 2종).
Map<String, dynamic> _diffObject(String owner) => {
      ..._phaseObject(owner),
      for (final b in _bands)
        for (final s in _stages) ...{
          'topography_${b}_$s': _url(owner, 'topography_${b}_$s'),
          'connectivity_${b}_$s': _url(owner, 'connectivity_${b}_$s'),
        },
    };

/// EEG 응답. 세션에 없는 phase·diff 는 서버가 null 로 내려준다.
/// [omitAbsent] 면 null 대신 키 자체가 없다 (새 필드를 모르는 옛 서버 응답).
/// diff 는 [diffCount] 개(기본: phase 수 - 1).
Map<String, dynamic> _eegJson(
  List<String> phases, {
  int? diffCount,
  bool omitAbsent = false,
}) {
  final nDiff = diffCount ?? phases.length - 1;
  final json = <String, dynamic>{};
  final faa = <String, dynamic>{};
  for (final k in _allPhases) {
    if (phases.contains(k)) {
      json[k] = _phaseObject(k);
      faa['faa_$k'] = _url('faa', 'faa_$k');
    } else if (!omitAbsent) {
      json[k] = null;
      faa['faa_$k'] = null;
    }
  }
  for (int i = 1; i <= 8; i++) {
    if (i <= nDiff) {
      json['diff$i'] = _diffObject('diff$i');
    } else if (!omitAbsent) {
      json['diff$i'] = null;
    }
  }
  json['faa'] = faa;
  return json;
}

/// phase 마다 [minutes] 분씩인 trigger 경계값 (경계 [boundaries] 개).
List<double> _evenTrigger(int boundaries, {double minutes = 2}) =>
    [for (int i = 0; i < boundaries; i++) i * minutes];

/// 구간 i 의 모든 epoch 을 수면단계 (i % 5) 로 채운다 (1분 = 2 epoch).
List<int> _stagesByInterval(List<double> trigger) => [
      for (int i = 0; i + 1 < trigger.length; i++)
        for (int e = 0; e < ((trigger[i + 1] - trigger[i]) * 2).round(); e++)
          i % 5,
    ];

/// 수면단계 [stage] 만 100% 인 행.
List<double> _only(int stage) =>
    [for (int s = 0; s < 5; s++) s == stage ? 100.0 : 0.0];

// ── RMSSD 시간 경과 ──
// 계약(클라이언트 utils/ecg/feature_extraction.py whole()): 점 i 는 녹화의
// [10·i 초, 10·i + 300 초) 5분 창의 RMSSD 다. 그래프에서 점 i 는 그 창의 가운데,
// 2.5 + i/6 분에 놓인다. 그 바깥은 끝 점의 값을 10초 간격으로 잇는다: 앞은 0분부터
// 첫 값, 뒤는 마지막 창의 끝(마지막 점 + 2.5분, 단 마지막 경계가 그 사이에 있으면
// 경계)까지 마지막 값. 끝 점에 값이 없으면 그쪽은 잇지 않는다.
// (구현의 상수·함수에서 가져오지 않는다.)

/// 녹화 [minutes] 분에서 클라이언트가 내는 RMSSD 점 개수.
int _rmssdCount(double minutes) {
  final seconds = minutes * 60;
  return seconds < 300 ? 0 : ((seconds - 300) / 10).floor() + 1;
}

/// RMSSD 값 [n] 개.
List<double> _rmssd(int n) => [for (int i = 0; i < n; i++) 20.0 + i % 7];

/// 점 i 의 시각(분).
double _x(int i) => 2.5 + i / 6;

/// 시각 x 가 든 구간 (경계 [b] 는 오름차순; 마지막 구간은 끝 너머까지).
int _segmentOf(double x, List<double> b) {
  var s = 0;
  while (s + 2 < b.length && x >= b[s + 1]) {
    s++;
  }
  return s;
}

/// 앞을 잇는 점 수: 0, 1/6, …, 2.5 − 1/6 분 (2.5분 / 10초).
const int _head = 15;

/// 값 [n] 개(마지막 값 있음)일 때 뒤를 잇는 끝 시각: 마지막 창의 끝, 단 trigger 가
/// 준 마지막 경계 [b].last 가 마지막 점과 창 끝 사이면 경계. trigger 가 없어 축을
/// 짐작한 경우([clamp] = false)는 자르지 않는다.
double _tailEnd(int n, List<double> b, {bool clamp = true}) {
  final xl = _x(n - 1);
  final windowEnd = xl + 2.5;
  return (clamp && b.last >= xl && b.last < windowEnd) ? b.last : windowEnd;
}

/// 점마다 (값이 모두 있을 때): 앞 15점은 0분부터 10초 간격에 첫 값, 가운데 점 i 는
/// 제 시각에 제 값, 뒤는 10초 간격에 마지막 값으로 끝 시각까지(10초 간격에 안
/// 맞으면 마지막 하나는 끝 시각에 딱). 모두 제 시각이 든 구간의 색이다.
void _expectPlacedByTime(MultiColorLineChartModel m, List<double> values,
    List<double> boundaries, {bool clamp = true}) {
  final n = values.length;
  final end = _tailEnd(n, boundaries, clamp: clamp);
  final expected = <(double, double)>[
    for (int k = 0; k < _head; k++) (k / 6, values.first),
    for (int i = 0; i < n; i++) (_x(i), values[i]),
    for (int k = 1; _x(n - 1) + k / 6 <= end + 1e-9; k++)
      (_x(n - 1) + k / 6, values.last),
  ];
  if (expected.last.$1 < end - 1e-9) expected.add((end, values.last));
  expect(m.dataList.length, expected.length);
  for (int j = 0; j < expected.length; j++) {
    final p = m.dataList[j];
    final (x, y) = expected[j];
    expect(p.x, closeTo(x, 1e-9), reason: '점 $j 의 시각');
    expect(p.y, y, reason: '점 $j 의 값');
    expect(p.lineColor, kSegmentColors[_segmentOf(x, boundaries)],
        reason: '점 $j (${x.toStringAsFixed(2)}분) 의 색');
  }
}

/// 구간별 점 개수 (색으로 센다).
List<int> _pointsPerSegment(MultiColorLineChartModel m, int segments) => [
      for (int s = 0; s < segments; s++)
        m.dataList.where((p) => p.lineColor == kSegmentColors[s]).length,
    ];

void main() {
  group('phase 모델 4종 (topography, connectivity, connectivity2, faa)', () {
    test('recovery3·recovery4 를 JSON 에서 읽어 byKey 로 돌려준다', () {
      final json = _eegJson(_phases9);
      for (final b in _bands) {
        final topo = TopographyModel.fromJson(json, b);
        final conn = ConnectivityModel.fromJson(json, b);
        final conn2 = Connectivity2Model.fromJson(json, b);
        for (final k in ['recovery3', 'recovery4']) {
          expect(topo.byKey(k), _url(k, 'topography_$b'));
          expect(conn.byKey(k), _url(k, 'connectivity_$b'));
          expect(conn2.byKey(k), _url(k, 'connectivity2_$b'));
        }
      }
      final faa = FaaModel.fromJson(json['faa']);
      expect(faa.byKey('recovery3'), '/media/faa/faa_recovery3.png');
      expect(faa.byKey('recovery4'), '/media/faa/faa_recovery4.png');
    });

    test('새 필드를 직접 읽을 수 있다 (통합 리포트는 byKey 가 아니라 필드로 읽는다)', () {
      final json = _eegJson(_phases9);
      final topo = TopographyModel.fromJson(json, 'alpha');
      expect(topo.recovery3, '/media/recovery3/topography_alpha.png');
      expect(topo.recovery4, '/media/recovery4/topography_alpha.png');
      final conn = ConnectivityModel.fromJson(json, 'alpha');
      expect(conn.recovery3, '/media/recovery3/connectivity_alpha.png');
      expect(conn.recovery4, '/media/recovery4/connectivity_alpha.png');
      final conn2 = Connectivity2Model.fromJson(json, 'alpha');
      expect(conn2.recovery3, '/media/recovery3/connectivity2_alpha.png');
      expect(conn2.recovery4, '/media/recovery4/connectivity2_alpha.png');
      final faa = FaaModel.fromJson(json['faa']);
      expect(faa.faa_recovery3, '/media/faa/faa_recovery3.png');
      expect(faa.faa_recovery4, '/media/faa/faa_recovery4.png');
    });

    test('9-phase 세션: 9개 키는 값이 있고 6-phase 의 recovery 는 null', () {
      final json = _eegJson(_phases9);
      final topo = TopographyModel.fromJson(json, 'delta');
      final conn = ConnectivityModel.fromJson(json, 'delta');
      final conn2 = Connectivity2Model.fromJson(json, 'delta');
      final faa = FaaModel.fromJson(json['faa']);
      for (final k in _phases9) {
        expect(topo.byKey(k), _url(k, 'topography_delta'), reason: k);
        expect(conn.byKey(k), _url(k, 'connectivity_delta'), reason: k);
        expect(conn2.byKey(k), _url(k, 'connectivity2_delta'), reason: k);
        expect(faa.byKey(k), _url('faa', 'faa_$k'), reason: k);
      }
      expect(topo.byKey('recovery'), isNull);
      expect(conn.byKey('recovery'), isNull);
      expect(conn2.byKey('recovery'), isNull);
      expect(faa.byKey('recovery'), isNull);
    });

    test('phase_defs 합집합의 모든 키를 byKey 가 안다 (case 누락 방지)', () {
      expect([for (final p in kPhaseSuperset) p.key], _allPhases);
      final json = _eegJson(_allPhases);
      final topo = TopographyModel.fromJson(json, 'gamma');
      final conn = ConnectivityModel.fromJson(json, 'gamma');
      final conn2 = Connectivity2Model.fromJson(json, 'gamma');
      final faa = FaaModel.fromJson(json['faa']);
      for (final p in kPhaseSuperset) {
        expect(topo.byKey(p.key), _url(p.key, 'topography_gamma'));
        expect(conn.byKey(p.key), _url(p.key, 'connectivity_gamma'));
        expect(conn2.byKey(p.key), _url(p.key, 'connectivity2_gamma'));
        expect(faa.byKey(p.key), _url('faa', 'faa_${p.key}'));
      }
    });

    test('없는 키는 null: 5-phase 세션의 recovery3·recovery4', () {
      // 서버가 null 로 내려주는 경우와, 키 자체가 없는 경우(옛 서버) 둘 다.
      for (final omit in [false, true]) {
        final json = _eegJson(_phases5, omitAbsent: omit);
        final topo = TopographyModel.fromJson(json, 'theta');
        final conn = ConnectivityModel.fromJson(json, 'theta');
        final conn2 = Connectivity2Model.fromJson(json, 'theta');
        final faa = FaaModel.fromJson(json['faa']);
        for (final k in ['recovery3', 'recovery4', 'stimulation3', 'recovery']) {
          expect(topo.byKey(k), isNull, reason: '$k omit=$omit');
          expect(conn.byKey(k), isNull, reason: '$k omit=$omit');
          expect(conn2.byKey(k), isNull, reason: '$k omit=$omit');
          expect(faa.byKey(k), isNull, reason: '$k omit=$omit');
        }
        expect(topo.recovery3, isNull);
        expect(topo.recovery4, isNull);
        expect(faa.faa_recovery3, isNull);
        expect(faa.faa_recovery4, isNull);
        // 있는 키는 그대로 읽힌다.
        for (final k in _phases5) {
          expect(topo.byKey(k), _url(k, 'topography_theta'), reason: k);
          expect(conn.byKey(k), _url(k, 'connectivity_theta'), reason: k);
          expect(conn2.byKey(k), _url(k, 'connectivity2_theta'), reason: k);
          expect(faa.byKey(k), _url('faa', 'faa_$k'), reason: k);
        }
      }
    });

    test('없는 키는 null: 6-phase 세션의 recovery1~4', () {
      final json = _eegJson(_phases6);
      final topo = TopographyModel.fromJson(json, 'beta');
      final faa = FaaModel.fromJson(json['faa']);
      for (final k in ['recovery1', 'recovery2', 'recovery3', 'recovery4']) {
        expect(topo.byKey(k), isNull, reason: k);
        expect(faa.byKey(k), isNull, reason: k);
      }
      for (final k in _phases6) {
        expect(topo.byKey(k), _url(k, 'topography_beta'), reason: k);
        expect(faa.byKey(k), _url('faa', 'faa_$k'), reason: k);
      }
    });

    test('모르는 키와 그림이 빠진 phase 객체는 null', () {
      final json = _eegJson(_phases9);
      final topo = TopographyModel.fromJson(json, 'alpha');
      final faa = FaaModel.fromJson(json['faa']);
      for (final k in ['recovery5', 'stimulation5', 'Recovery3', 'faa_recovery3', '']) {
        expect(topo.byKey(k), isNull, reason: "'$k'");
        expect(faa.byKey(k), isNull, reason: "'$k'");
      }
      // phase 객체는 있는데 그 대역의 그림 키가 없다.
      json['recovery3'] = <String, dynamic>{};
      expect(TopographyModel.fromJson(json, 'alpha').byKey('recovery3'), isNull);
      expect(ConnectivityModel.fromJson(json, 'alpha').byKey('recovery3'), isNull);
      expect(Connectivity2Model.fromJson(json, 'alpha').byKey('recovery3'), isNull);
    });
  });

  group('diff 모델 5종', () {
    test('diff6~diff8 을 JSON 에서 읽어 byIndex(5~7) 로 돌려준다', () {
      final json = _eegJson(_phases9);
      for (final b in _bands) {
        final topo = DiffTopographyModel.fromJson(json, b);
        final conn = DiffConnectivityModel.fromJson(json, b);
        final conn2 = DiffConnectivity2Model.fromJson(json, b);
        for (int i = 5; i <= 7; i++) {
          final d = 'diff${i + 1}';
          expect(topo.byIndex(i), _url(d, 'topography_$b'));
          expect(conn.byIndex(i), _url(d, 'connectivity_$b'));
          expect(conn2.byIndex(i), _url(d, 'connectivity2_$b'));
        }
        for (final s in _stages) {
          final stageTopo = DiffStageTopographyModel.fromJson(json, b, s);
          final stageConn = DiffStageConnectivityModel.fromJson(json, b, s);
          for (int i = 5; i <= 7; i++) {
            final d = 'diff${i + 1}';
            expect(stageTopo.byIndex(i), _url(d, 'topography_${b}_$s'));
            expect(stageConn.byIndex(i), _url(d, 'connectivity_${b}_$s'));
          }
        }
      }
    });

    test('새 필드를 직접 읽을 수 있다', () {
      final json = _eegJson(_phases9);
      final topo = DiffTopographyModel.fromJson(json, 'sigma');
      expect(topo.diff6, '/media/diff6/topography_sigma.png');
      expect(topo.diff7, '/media/diff7/topography_sigma.png');
      expect(topo.diff8, '/media/diff8/topography_sigma.png');
      final conn = DiffConnectivityModel.fromJson(json, 'sigma');
      expect([conn.diff6, conn.diff7, conn.diff8], [
        '/media/diff6/connectivity_sigma.png',
        '/media/diff7/connectivity_sigma.png',
        '/media/diff8/connectivity_sigma.png',
      ]);
      final conn2 = DiffConnectivity2Model.fromJson(json, 'sigma');
      expect([conn2.diff6, conn2.diff7, conn2.diff8], [
        '/media/diff6/connectivity2_sigma.png',
        '/media/diff7/connectivity2_sigma.png',
        '/media/diff8/connectivity2_sigma.png',
      ]);
      final stageTopo = DiffStageTopographyModel.fromJson(json, 'sigma', 'n2');
      expect([stageTopo.diff6, stageTopo.diff7, stageTopo.diff8], [
        '/media/diff6/topography_sigma_n2.png',
        '/media/diff7/topography_sigma_n2.png',
        '/media/diff8/topography_sigma_n2.png',
      ]);
      final stageConn = DiffStageConnectivityModel.fromJson(json, 'sigma', 'n2');
      expect([stageConn.diff6, stageConn.diff7, stageConn.diff8], [
        '/media/diff6/connectivity_sigma_n2.png',
        '/media/diff7/connectivity_sigma_n2.png',
        '/media/diff8/connectivity_sigma_n2.png',
      ]);
    });

    test('9-phase 세션: byIndex(0~7) 은 diff1~diff8, 범위 밖은 null', () {
      final json = _eegJson(_phases9);
      final topo = DiffTopographyModel.fromJson(json, 'delta');
      final conn = DiffConnectivityModel.fromJson(json, 'delta');
      final conn2 = DiffConnectivity2Model.fromJson(json, 'delta');
      final stageTopo = DiffStageTopographyModel.fromJson(json, 'delta', 'rem');
      final stageConn = DiffStageConnectivityModel.fromJson(json, 'delta', 'rem');
      for (int i = 0; i < 8; i++) {
        final d = 'diff${i + 1}';
        expect(topo.byIndex(i), _url(d, 'topography_delta'), reason: d);
        expect(conn.byIndex(i), _url(d, 'connectivity_delta'), reason: d);
        expect(conn2.byIndex(i), _url(d, 'connectivity2_delta'), reason: d);
        expect(stageTopo.byIndex(i), _url(d, 'topography_delta_rem'), reason: d);
        expect(stageConn.byIndex(i), _url(d, 'connectivity_delta_rem'), reason: d);
      }
      for (final i in [-1, 8, 9, 100]) {
        expect(topo.byIndex(i), isNull, reason: '$i');
        expect(conn.byIndex(i), isNull, reason: '$i');
        expect(conn2.byIndex(i), isNull, reason: '$i');
        expect(stageTopo.byIndex(i), isNull, reason: '$i');
        expect(stageConn.byIndex(i), isNull, reason: '$i');
      }
    });

    test('diffSeqFor 가 내는 모든 슬롯을 byIndex 가 안다 (case 누락 방지)', () {
      final json = _eegJson(_phases9);
      final topo = DiffTopographyModel.fromJson(json, 'beta');
      final conn = DiffConnectivityModel.fromJson(json, 'beta');
      final conn2 = DiffConnectivity2Model.fromJson(json, 'beta');
      final stageTopo = DiffStageTopographyModel.fromJson(json, 'beta', 'wake');
      final stageConn = DiffStageConnectivityModel.fromJson(json, 'beta', 'wake');
      for (final n in [2, 3, 4, 5, 6, 7, 8, 9, 12]) {
        for (final d in diffSeqFor(n)) {
          final owner = 'diff${d.index + 1}';
          expect(topo.byIndex(d.index), _url(owner, 'topography_beta'));
          expect(conn.byIndex(d.index), _url(owner, 'connectivity_beta'));
          expect(conn2.byIndex(d.index), _url(owner, 'connectivity2_beta'));
          expect(stageTopo.byIndex(d.index), _url(owner, 'topography_beta_wake'));
          expect(stageConn.byIndex(d.index), _url(owner, 'connectivity_beta_wake'));
        }
      }
    });

    test('없는 diff 는 null: 5-phase 세션의 diff5~diff8', () {
      for (final omit in [false, true]) {
        final json = _eegJson(_phases5, omitAbsent: omit);
        final topo = DiffTopographyModel.fromJson(json, 'theta');
        final conn = DiffConnectivityModel.fromJson(json, 'theta');
        final conn2 = DiffConnectivity2Model.fromJson(json, 'theta');
        final stageTopo = DiffStageTopographyModel.fromJson(json, 'theta', 'n3');
        final stageConn = DiffStageConnectivityModel.fromJson(json, 'theta', 'n3');
        for (int i = 0; i < 4; i++) {
          final d = 'diff${i + 1}';
          expect(topo.byIndex(i), _url(d, 'topography_theta'), reason: d);
          expect(conn.byIndex(i), _url(d, 'connectivity_theta'), reason: d);
          expect(conn2.byIndex(i), _url(d, 'connectivity2_theta'), reason: d);
          expect(stageTopo.byIndex(i), _url(d, 'topography_theta_n3'), reason: d);
          expect(stageConn.byIndex(i), _url(d, 'connectivity_theta_n3'), reason: d);
        }
        for (int i = 4; i < 8; i++) {
          expect(topo.byIndex(i), isNull, reason: 'diff${i + 1} omit=$omit');
          expect(conn.byIndex(i), isNull, reason: 'diff${i + 1} omit=$omit');
          expect(conn2.byIndex(i), isNull, reason: 'diff${i + 1} omit=$omit');
          expect(stageTopo.byIndex(i), isNull, reason: 'diff${i + 1} omit=$omit');
          expect(stageConn.byIndex(i), isNull, reason: 'diff${i + 1} omit=$omit');
        }
        expect([topo.diff6, topo.diff7, topo.diff8], [null, null, null]);
      }
    });

    test('없는 diff 는 null: 6-phase 세션은 diff5 까지', () {
      final json = _eegJson(_phases6);
      final topo = DiffTopographyModel.fromJson(json, 'alpha');
      final stageConn = DiffStageConnectivityModel.fromJson(json, 'alpha', 'n1');
      expect(topo.byIndex(4), '/media/diff5/topography_alpha.png');
      expect(stageConn.byIndex(4), '/media/diff5/connectivity_alpha_n1.png');
      for (int i = 5; i < 8; i++) {
        expect(topo.byIndex(i), isNull, reason: 'diff${i + 1}');
        expect(stageConn.byIndex(i), isNull, reason: 'diff${i + 1}');
      }
    });
  });

  group('SleepPhaseDistributionModel (trigger 경계 -> phase 별 수면단계 비율)', () {
    test('9-phase: 9행, 라벨은 짧은 표기', () {
      final trigger = _evenTrigger(10);
      final stages = _stagesByInterval(trigger);
      // 마지막 phase(Rec4) 4 epoch 을 N3 2개 + REM 2개로 바꾼다.
      stages.setRange(32, 36, [3, 3, 4, 4]);
      final m = SleepPhaseDistributionModel.fromJson(stages, trigger);
      expect(m.phaseLabels, [
        'Baseline', 'Stim1', 'Rec1', 'Stim2', 'Rec2',
        'Stim3', 'Rec3', 'Stim4', 'Rec4',
      ]);
      expect(m.data, [
        _only(0), _only(1), _only(2), _only(3), _only(4),
        _only(0), _only(1), _only(2),
        [0.0, 0.0, 0.0, 50.0, 50.0],
      ]);
    });

    test('1/3/5/6-phase: 행 수와 라벨이 예전과 같다', () {
      const expected = {
        2: ['Baseline'],
        4: ['Baseline', 'Stim1', 'Rec1'],
        6: ['Baseline', 'Stim1', 'Rec1', 'Stim2', 'Rec2'],
        7: ['Baseline', 'Stim1', 'Stim2', 'Stim3', 'Stim4', 'Rec'],
      };
      expected.forEach((boundaries, labels) {
        final trigger = _evenTrigger(boundaries);
        final m = SleepPhaseDistributionModel.fromJson(
            _stagesByInterval(trigger), trigger);
        expect(m.phaseLabels, labels, reason: '경계 $boundaries개');
        expect(m.data, [for (int i = 0; i < labels.length; i++) _only(i % 5)],
            reason: '경계 $boundaries개');
      });
    });

    test('중간에 끝난 세션(경계 3/5/8/9개): 9-phase 순서의 앞부분', () {
      const nine = [
        'Baseline', 'Stim1', 'Rec1', 'Stim2', 'Rec2',
        'Stim3', 'Rec3', 'Stim4', 'Rec4',
      ];
      for (final boundaries in [3, 5, 8, 9]) {
        final trigger = _evenTrigger(boundaries);
        final m = SleepPhaseDistributionModel.fromJson(
            _stagesByInterval(trigger), trigger);
        expect(m.phaseLabels, nine.sublist(0, boundaries - 1),
            reason: '경계 $boundaries개');
        expect(m.data, [for (int i = 0; i < boundaries - 1; i++) _only(i % 5)],
            reason: '경계 $boundaries개');
      }
    });

    test('경계 11개 이상: 9번째 phase 가 녹화 끝까지 간다', () {
      // 경계 12개(2분 간격, 끝 22분). 9번째 phase 는 16분~22분 = epoch 32~43.
      final trigger = _evenTrigger(12);
      final stages = _stagesByInterval(trigger);
      stages.setRange(32, 44, [3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4]);
      final m = SleepPhaseDistributionModel.fromJson(stages, trigger);
      expect(m.phaseLabels.length, 9);
      expect(m.phaseLabels.last, 'Rec4');
      expect(m.data.sublist(0, 8), [for (int i = 0; i < 8; i++) _only(i % 5)]);
      expect(m.data[8][3], closeTo(100 / 3, 1e-9));
      expect(m.data[8][4], closeTo(200 / 3, 1e-9));
      expect(m.data[8].sublist(0, 3), [0.0, 0.0, 0.0]);
    });

    test('경계가 2개 미만이면 행이 없다', () {
      for (final trigger in [<double>[], <double>[0]]) {
        final m = SleepPhaseDistributionModel.fromJson([0, 1, 2, 3], trigger);
        expect(m.data, isEmpty);
        expect(m.phaseLabels, isEmpty);
      }
    });
  });

  group('MultiColorLineChartModel (RMSSD 시간축과 구간 색)', () {
    MultiColorLineChartModel build(List<double> intervals, List<dynamic> values,
            {double maxX = 50}) =>
        MultiColorLineChartModel.fromJson(values,
            finalAxisMaxX: maxX, intervals: intervals);

    test('점은 제 시각(5분 창의 가운데)에 놓이고, 앞뒤 2.5분은 끝 점의 값으로 이어 축 양 끝에 닿는다', () {
      // 9-phase, 길이가 다른 phase (마지막 회복은 3분), 녹화 64.35분.
      const intervals = [0.0, 8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0, 61.0, 64.0];
      final values = _rmssd(_rmssdCount(64.35));
      expect(values.length, 357); // 전제: 클라이언트가 내는 개수
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      expect(m.dataList[_head].x, 2.5); // 실제 첫 점 (첫 창 0~5분의 가운데)
      expect(m.dataList[_head + 356].x, closeTo(61.83, 0.01)); // 실제 마지막 점: 녹화 끝 2.5분 전
      expect(m.dataList.first.x, 0); // 곡선은 축 왼쪽 끝에서 시작한다
      // 오른쪽은 마지막 경계(64분)까지 — 마지막 창의 끝(64.33분)보다 경계가 앞이다
      expect(m.dataList.last.x, closeTo(64, 1e-9));
      expect(m.dataList.take(_head).every((p) => p.y == values.first), isTrue);
      expect(m.dataList.skip(_head + 357).every((p) => p.y == values.last), isTrue);
      expect(m.minX, 0);
      expect(m.maxX, 64); // 축은 마지막 경계(원본 파일 길이, 분 단위 내림)까지 그대로
    });

    test('점 개수가 아니라 시각으로 phase 를 나눈다 (phase 길이가 다를 때)', () {
      const intervals = [0.0, 8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0, 61.0, 64.0];
      final m = build(intervals, _rmssd(_rmssdCount(64.35)));
      // 10초 간격이라 8분 phase 는 48점, 5분 phase 는 30점. 첫 phase 는 0~2.5분을 이어
      // 48점, 마지막 3분 phase 는 61분부터 축 끝 64분까지 19점(끝 점 포함).
      // (예전 방식은 모두 39~40점씩이었다.)
      expect(_pointsPerSegment(m, 9), [48, 48, 48, 48, 48, 48, 48, 30, 19]);
      // 3분 걸린 phase 와 8분 걸린 phase 를 구분한다: 61분 이후의 점만 마지막 색이다.
      for (final p in m.dataList) {
        expect(p.lineColor == kSegmentColors[8], p.x >= 61, reason: '${p.x}분');
      }
    });

    test('9-phase: 구간 9개가 팔레트 순서대로 서로 다른 색이다', () {
      final intervals = _evenTrigger(10, minutes: 5); // 0 ~ 45분
      final values = _rmssd(_rmssdCount(45));
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      final order = <Color>[];
      for (final p in m.dataList) {
        if (order.isEmpty || order.last != p.lineColor) order.add(p.lineColor);
      }
      expect(order, kSegmentColors); // 시간 순으로 9색이 한 번씩
      expect({for (final c in order) c.toARGB32()}.length, 9);
      expect(m.intervalX, intervals);
      expect(m.maxX, 45);
    });

    test('1/3/5/6-phase: 색은 예전과 같다 (앞 6색)', () {
      const oldColors = [
        Colors.red, Colors.orange, Colors.yellow,
        Colors.green, Colors.blue, Colors.purple,
      ];
      for (final segments in [1, 3, 5, 6]) {
        final intervals = _evenTrigger(segments + 1, minutes: 5);
        final values = _rmssd(_rmssdCount(segments * 5.0));
        final m = build(intervals, values);
        _expectPlacedByTime(m, values, intervals);
        expect({for (final p in m.dataList) p.lineColor},
            oldColors.sublist(0, segments).toSet(),
            reason: '$segments-phase');
        expect(identical(m.intervalX, intervals), isTrue,
            reason: '$segments-phase');
        expect(m.maxX, segments * 5.0, reason: '$segments-phase');
      }
    });

    test('경계 11개 이상: 구간은 9개이고 9번째가 녹화 끝까지 간다', () {
      final intervals = _evenTrigger(12, minutes: 5); // 0 ~ 55분
      final values = _rmssd(_rmssdCount(55));
      final m = build(intervals, values);
      const used = [0.0, 5.0, 10.0, 15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 55.0];
      expect(m.intervalX, used);
      expect(m.maxX, 55);
      _expectPlacedByTime(m, values, used);
      expect(m.dataList.last.lineColor, kSegmentColors[8]);
      expect(m.dataList.where((p) => p.x >= 40).every((p) => p.lineColor == kSegmentColors[8]), isTrue);
      // 받은 목록은 건드리지 않는다.
      expect(intervals.length, 12);
    });

    test('trigger 가 없으면 finalAxisMaxX 를 5등분한 구간으로 색을 나눈다', () {
      final values = _rmssd(_rmssdCount(50));
      final m = build(const [], values, maxX: 50);
      expect(m.intervalX, [0.0, 10.0, 20.0, 30.0, 40.0, 50.0]);
      _expectPlacedByTime(m, values, m.intervalX, clamp: false);
      expect(m.maxX, 50);
    });

    test('곡선이 마지막 경계보다 뒤까지 가면 축을 늘려 잘리지 않게 한다 (마지막 창의 끝까지)', () {
      final values = _rmssd(_rmssdCount(64));
      final m = build(const [], values, maxX: 50); // 녹화 길이를 모르는 옛 세션
      _expectPlacedByTime(m, values, m.intervalX, clamp: false);
      expect(m.dataList[_head + values.length - 1].x, greaterThan(50)); // 실제 마지막 점
      expect(m.dataList.last.x, closeTo(64, 1e-9)); // 마지막 창의 끝 = 녹화 끝
      expect(m.maxX, m.dataList.last.x);
      expect(m.dataList.last.lineColor, kSegmentColors[4]); // 마지막 구간의 색
    });

    test('trigger 가 없어 축 길이를 짐작한 경우 그 짐작에 맞춰 자르지 않는다', () {
      final values = _rmssd(_rmssdCount(52.4)); // 마지막 점 49.83분, 마지막 창의 끝 52.33분
      final m = build(const [], values, maxX: 50); // 짐작한 축 50분이 그 사이
      _expectPlacedByTime(m, values, m.intervalX, clamp: false);
      expect(m.dataList.last.x, closeTo(52.33, 0.01));
      expect(m.maxX, m.dataList.last.x);
    });

    test('trigger 의 마지막 경계가 마지막 점보다 앞이면 마지막 창의 끝까지 그리고 축을 늘린다', () {
      const intervals = [0.0, 10.0, 40.0];
      final values = _rmssd(_rmssdCount(50)); // 마지막 점 47.5분 > 경계 40분
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      expect(m.dataList.last.x, closeTo(50, 1e-9));
      expect(m.maxX, closeTo(50, 1e-9));
    });

    test('마지막 경계가 마지막 점과 같으면 뒤는 잇지 않는다 (경계를 녹화 끝으로 믿는다)', () {
      final m = build(const [0.0, 3.0], [20.0, 21.0, 22.0, 23.0]); // 마지막 점 3.0분 = 경계
      expect(m.dataList.length, _head + 4);
      expect(m.dataList.last.x, closeTo(3.0, 1e-9));
      expect(m.dataList.last.y, 23.0);
      expect(m.maxX, 3.0);
    });

    test('마지막 경계가 마지막 창의 끝보다 뒤면 창 끝까지만 잇는다 (자료가 없는 곳은 비운다)', () {
      const intervals = [0.0, 10.0, 30.0]; // 경계는 30분인데 RMSSD 는 25분 녹화분
      final values = _rmssd(_rmssdCount(25));
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      expect(m.dataList.last.x, closeTo(25, 1e-9));
      expect(m.maxX, 30);
    });

    test('마지막 경계가 10초 칸 사이면 마지막 점을 경계에 딱 놓는다', () {
      const intervals = [0.0, 9.05];
      final values = _rmssd(_rmssdCount(10)); // 마지막 점 7.5분, 마지막 창의 끝 10분
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      final xs = [for (final p in m.dataList) p.x];
      expect(xs.last, 9.05);
      expect(xs[xs.length - 2], closeTo(9.0, 1e-9));
      expect(m.maxX, 9.05);
    });

    test('점이 하나뿐이면 그 창(0~5분)을 그대로 그린다', () {
      final m = build(const [0.0, 6.0], [42.0]);
      expect(m.dataList.length, _head + 1 + 15);
      expect(m.dataList.first.x, 0);
      expect(m.dataList[_head].x, 2.5);
      expect(m.dataList.last.x, closeTo(5, 1e-9));
      expect(m.dataList.every((p) => p.y == 42.0), isTrue);
      expect(m.maxX, 6);
    });

    test('점이 phase 수보다 적어도 시각대로 놓인다 (앞뒤를 이어 모든 phase 에 색이 있다)', () {
      final intervals = [for (int k = 0; k <= 9; k++) k.toDouble()]; // 1분짜리 phase 9개
      final values = _rmssd(_rmssdCount(9)); // 25점, 2.5 ~ 6.5분
      final m = build(intervals, values);
      _expectPlacedByTime(m, values, intervals);
      expect({for (final p in m.dataList) p.lineColor}, kSegmentColors.toSet());
      // 0 ~ 2.5분은 첫 창(0~5분)의 값, 6.5 ~ 9분은 마지막 창(4~9분)의 값
      expect(m.dataList.where((p) => p.x < 2.5).every((p) => p.y == values.first), isTrue);
      expect(m.dataList.where((p) => p.x > 6.5 + 1e-9).every((p) => p.y == values.last), isTrue);
      expect(m.dataList.last.x, closeTo(9, 1e-9));
      expect(m.intervalX.length, 10); // 범례는 9구간 그대로
    });

    test('빈 목록, 값이 없는 점', () {
      final empty = build(const [0.0, 10.0], const []);
      expect(empty.dataList, isEmpty);
      expect(empty.maxX, 50);
      // 값이 없는 점은 빈 점(NaN)이 되어 선이 끊기고, 뒤 점은 제 시각에 그대로 놓인다.
      // 첫 점은 값이 있어 앞 2.5분을 그 값으로 잇고, 마지막 점은 값이 없어 뒤는 잇지 않는다.
      final m = build(const [0.0, 10.0], [20.0, null, 22, 23.5, 'x', double.infinity]);
      expect([for (final p in m.dataList) p.x], [
        for (int k = 0; k < _head; k++) closeTo(k / 6, 1e-9),
        for (int i = 0; i < 6; i++) closeTo(_x(i), 1e-9),
      ]);
      expect(m.dataList.take(_head).every((p) => p.y == 20.0), isTrue);
      expect([for (final p in m.dataList.skip(_head)) p.y.isNaN], [false, true, false, false, true, true]);
      expect([for (final p in m.dataList.skip(_head).where((p) => !p.y.isNaN)) p.y], [20.0, 22.0, 23.5]);
      expect([m.minY, m.maxY], [20.0 - 0.7, 23.5 + 0.7]); // 빈 점은 세로축에 들어가지 않는다
      expect(m.maxX, 10); // 축을 늘리는 것도 값이 있는 점만 본다
      expect(build(const [0.0, 10.0], [null, null]).dataList, isEmpty);
    });

    test('첫 점에 값이 없으면 앞은 잇지 않는다 (뒤는 잇는다)', () {
      final m = build(const [0.0, 10.0], [null, 21.0, 22.0]);
      expect(m.dataList.first.x, 2.5); // 첫 점(빈 점)부터 시작한다
      expect(m.dataList.first.y.isNaN, isTrue);
      expect(m.dataList.where((p) => p.x < 2.5), isEmpty);
      // 뒤는 마지막 점(2.83분)의 값으로 마지막 창의 끝(5.33분)까지
      expect(m.dataList.last.x, closeTo(_x(2) + 2.5, 1e-9));
      expect(m.dataList.last.y, 22.0);
      expect(m.dataList.length, 3 + 15);
      expect(m.maxX, 10);
    });

    test('같은 경계가 겹치면(길이 0 인 phase) 그 phase 에는 점이 없다', () {
      const intervals = [0.0, 8.0, 8.0, 16.0, 20.0];
      final m = build(intervals, _rmssd(_rmssdCount(20.5)));
      expect(m.dataList.any((p) => p.lineColor == kSegmentColors[1]), isFalse);
      expect(m.dataList.where((p) => p.x >= 8 && p.x < 16).every((p) => p.lineColor == kSegmentColors[2]), isTrue);
    });

    test('세로축: 값의 범위에 위아래로 한 칸(범위/5)씩 여유', () {
      final m = build(const [0.0, 10.0], [10.0, 20.0, 15.0]);
      expect(m.intervalY, 2.0);
      expect(m.minY, 8.0);
      expect(m.maxY, 22.0);
      final flat = build(const [0.0, 10.0], [7.0, 7.0]);
      expect(flat.intervalY, 1.0);
      expect([flat.minY, flat.maxY], [6.0, 8.0]);
    });
  });

  // 2026-12 부터 클라이언트(beats.rmssd_curve)는 점마다 시각을 붙여 [[창 가운데 시각(초), 값], ...] 로
  // 보낸다: 0초부터 녹화 끝까지 10초 간격, 양 끝 2.5분은 녹화 안에 든 부분만 쓴 창의 실제 값.
  group('MultiColorLineChartModel (시각이 붙은 RMSSD 목록)', () {
    MultiColorLineChartModel build(List<double> intervals, List<dynamic> values,
            {double maxX = 50}) =>
        MultiColorLineChartModel.fromJson(values,
            finalAxisMaxX: maxX, intervals: intervals);

    /// 녹화 [seconds] 초(첫 마커부터)에서 클라이언트가 보내는 목록.
    List<List<double>> timed(double seconds) => [
          for (int k = 0; k * 10 <= seconds; k++) [k * 10.0, 30.0 + k % 5],
        ];

    test('점은 붙은 시각에 놓이고 0분부터 녹화 끝까지 이어진다 (양 끝을 잇지 않는다)', () {
      const intervals = [0.0, 8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0, 61.0, 64.0];
      final pts = timed(3861); // 64.35분
      final m = build(intervals, pts);
      expect(m.dataList.length, pts.length);
      for (int j = 0; j < pts.length; j++) {
        final x = pts[j][0] / 60;
        expect(m.dataList[j].x, closeTo(x, 1e-9), reason: '점 $j 의 시각');
        expect(m.dataList[j].y, pts[j][1], reason: '점 $j 의 값');
        expect(m.dataList[j].lineColor, kSegmentColors[_segmentOf(x, intervals)],
            reason: '점 $j (${x.toStringAsFixed(2)}분) 의 색');
      }
      expect(m.dataList.first.x, 0);
      expect(m.dataList.last.x, closeTo(3860 / 60, 1e-9));
      // 마지막 점(64.33분)이 마지막 경계(64분, 원본 길이 내림)보다 뒤다: 실제 값이라 축을 늘려 보여 준다
      expect(m.maxX, closeTo(3860 / 60, 1e-9));
      // phase 마다 점 수가 시간에 비례한다 (8분 = 48점, 5분 = 30점, 마지막 3.33분은 21점)
      expect(_pointsPerSegment(m, 9), [48, 48, 48, 48, 48, 48, 48, 30, 21]);
    });

    test('마지막 경계가 마지막 점보다 뒤면 축은 경계까지 (자료가 없는 곳은 비운다)', () {
      final m = build(const [0.0, 10.0, 30.0], timed(1500)); // 25분 자료, 경계 30분
      expect(m.dataList.last.x, closeTo(25, 1e-9));
      expect(m.maxX, 30);
    });

    test('값이 없는 점은 선을 끊고, 시각을 알 수 없는 원소는 건너뛴다', () {
      final m = build(const [0.0, 10.0], [
        [0, 20.0], [10, null], [20, 22], ['x', 5.0], [30], 7, [40, double.infinity], [50, 25.5],
      ]);
      expect([for (final p in m.dataList) p.x],
          [for (final s in [0, 10, 20, 40, 50]) closeTo(s / 60, 1e-9)]);
      expect([for (final p in m.dataList) p.y.isNaN], [false, true, false, true, false]);
      expect([m.minY, m.maxY], [20.0 - 1.1, 25.5 + 1.1]);
      expect(m.maxX, 10);
    });

    test('값이 하나도 없거나 시각을 알 수 없으면 빈 그래프', () {
      expect(build(const [0.0, 10.0], [[0, null], [10, 'x']]).dataList, isEmpty);
      expect(build(const [0.0, 10.0], [['a', 1.0], <dynamic>[]]).dataList, isEmpty);
    });

    test('trigger 가 없으면 짐작한 5구간으로 색을 나누고, 점이 그보다 뒤면 축을 늘린다', () {
      final m = build(const [], timed(3000), maxX: 40); // 50분 자료, 짐작한 축 40분
      expect(m.intervalX, [0.0, 8.0, 16.0, 24.0, 32.0, 40.0]);
      expect(m.dataList.last.x, closeTo(50, 1e-9));
      expect(m.maxX, closeTo(50, 1e-9));
      expect(m.dataList.where((p) => p.x >= 32).every((p) => p.lineColor == kSegmentColors[4]), isTrue);
    });
  });
}
