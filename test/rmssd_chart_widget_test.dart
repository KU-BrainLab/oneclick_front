// RMSSD 시간 경과 그래프(MultiColorLineChartWidget)를 실제로 그려 보는 테스트.
//
// 모델 테스트(phase_models_test.dart)는 점의 시각과 색만 본다. 여기서는 Syncfusion
// LineSeries 가 그 점들로 그린 선분을 본다: 선분 j(점 j -> 점 j+1)의 색은 점 j 의
// 색이다. 그래서 phase 가 바뀌는 곳의 색이 정확한지, 값이 없는 점에서 선이 끊기는지
// (없는 선을 긋지 않는지)를 확인한다.
//   flutter test --no-pub test/rmssd_chart_widget_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnifit_front/models/multi_color_line_chart_model.dart';
import 'package:omnifit_front/models/phase_defs.dart';
import 'package:omnifit_front/widget/page1/multi_color_line_chart_widget.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

/// 녹화 [minutes] 분에서 클라이언트가 내는 RMSSD 점 개수 (5분 창, 10초 간격).
int _count(double minutes) {
  final s = minutes * 60;
  return s < 300 ? 0 : ((s - 300) / 10).floor() + 1;
}

List<dynamic> _values(int n) => [for (int i = 0; i < n; i++) 20.0 + i % 7];

Future<LineSeriesRenderer> _pump(WidgetTester tester, MultiColorLineChartModel m) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // 테스트 글꼴(글자마다 1em 네모)로는 140px 범례가 넘친다 - 글꼴 탓이라 넘침 보고만 무시한다.
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ListView(children: [MultiColorLineChartWidget(model: m, maxX: m.maxX)]))));
  await tester.pumpAndSettle();
  final renderers = tester.renderObjectList(find.byWidgetPredicate((w) => w is LineSeries)).toList();
  expect(renderers.length, 1);
  return renderers.first as LineSeriesRenderer;
}

/// 그려진 선분마다 (시작 시각, 끝 시각, 색).
List<(double, double, Color)> _drawn(LineSeriesRenderer r) => [
      for (int j = 0; j < r.segments.length; j++)
        if ((r.segments[j] as LineSegment).points.length == 2)
          (
            r.xValues[j].toDouble(),
            r.xValues[j + 1].toDouble(),
            (r.segments[j] as LineSegment).strokePaint.color,
          ),
    ];

void main() {
  const nine = [0.0, 8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0, 61.0, 64.0];

  testWidgets('9-phase: 선분의 색이 그 시각의 phase 색이다 (경계에서 넘치지 않는다)', (tester) async {
    final m = MultiColorLineChartModel.fromJson(_values(_count(64.35)), finalAxisMaxX: 64, intervals: nine);
    final r = await _pump(tester, m);
    expect(tester.takeException(), isNull);
    final drawn = _drawn(r);
    expect(drawn.length, m.dataList.length - 1);
    for (final (x1, x2, color) in drawn) {
      // 선분 전체가 한 phase 안에 있고, 그 phase 의 색이다 (경계는 분 단위라 경계에 점이 있다)
      final phase = segmentAt(x1, nine);
      expect(segmentAt(x2 - 1e-9, nine), phase, reason: '$x1..$x2 분');
      expect(color.toARGB32(), kSegmentColors[phase].toARGB32(), reason: '$x1..$x2 분');
    }
  });

  testWidgets('값이 없는 점에서는 선이 끊긴다 (건너편까지 잇지 않는다)', (tester) async {
    final v = _values(_count(30));
    for (int i = 30; i <= 60; i++) {
      v[i] = null; // 7.5 ~ 12.5 분, 8분 경계를 가로지른다
    }
    const b = [0.0, 8.0, 16.0, 24.0, 30.0];
    final m = MultiColorLineChartModel.fromJson(v, finalAxisMaxX: 30, intervals: b);
    final r = await _pump(tester, m);
    expect(tester.takeException(), isNull);
    final drawn = _drawn(r);
    for (final (x1, x2, _) in drawn) {
      expect(x2 - x1, lessThan(10 / 60 + 1e-9), reason: '$x1..$x2 분: 빈 점을 건너뛴 선');
    }
    expect(drawn.length, m.dataList.length - 1 - 32); // 빈 점 31개에 닿는 선분 32개가 빠진다
  });

  testWidgets('곡선이 축 왼쪽 끝(0분)에서 오른쪽 끝(마지막 경계)까지 끊김 없이 이어진다', (tester) async {
    final m = MultiColorLineChartModel.fromJson(_values(_count(64.35)), finalAxisMaxX: 64, intervals: nine);
    final r = await _pump(tester, m);
    expect(tester.takeException(), isNull);
    final drawn = _drawn(r);
    expect(m.minX, 0);
    expect(m.maxX, 64);
    expect(drawn.first.$1, 0);
    expect(drawn.last.$2, closeTo(64, 1e-9));
    for (int j = 1; j < drawn.length; j++) {
      expect(drawn[j].$1, drawn[j - 1].$2, reason: '선분 $j 앞이 끊겼다');
    }
    // 앞 2.5분은 Baseline 색, 뒤(61분~)는 마지막 회복 색
    expect(drawn.first.$3.toARGB32(), kSegmentColors[0].toARGB32());
    expect(drawn.last.$3.toARGB32(), kSegmentColors[8].toARGB32());
  });

  testWidgets('시각이 붙은 목록: 0분부터 녹화 끝까지 실제 점으로, 선분마다 그 시각의 phase 색', (tester) async {
    // 클라이언트 beats.rmssd_curve 의 꼴: [[창 가운데 시각(초), 값], ...], 0초부터 10초 간격
    final pts = [for (int k = 0; k * 10 <= 3861; k++) [k * 10.0, 20.0 + k % 7]];
    final m = MultiColorLineChartModel.fromJson(pts, finalAxisMaxX: 64, intervals: nine);
    final r = await _pump(tester, m);
    expect(tester.takeException(), isNull);
    final drawn = _drawn(r);
    expect(drawn.length, pts.length - 1);
    expect(drawn.first.$1, 0);
    expect(drawn.last.$2, closeTo(3860 / 60, 1e-9));
    for (final (x1, x2, color) in drawn) {
      final phase = segmentAt(x1, nine);
      expect(segmentAt(x2 - 1e-9, nine), phase, reason: '$x1..$x2 분');
      expect(color.toARGB32(), kSegmentColors[phase].toARGB32(), reason: '$x1..$x2 분');
    }
  });

  testWidgets('점 하나, 둘, 없음, 값이 모두 없음: 예외 없이 그린다', (tester) async {
    for (final n in [1, 2]) {
      final m = MultiColorLineChartModel.fromJson(_values(n), finalAxisMaxX: 6, intervals: const [0.0, 6.0]);
      await _pump(tester, m);
      expect(tester.takeException(), isNull, reason: '점 $n 개');
    }
    for (final values in const [<dynamic>[], <dynamic>[null, 'x', double.nan]]) {
      final m = MultiColorLineChartModel.fromJson(values, finalAxisMaxX: 6, intervals: const [0.0, 6.0]);
      expect(m.dataList, isEmpty);
      await _pump(tester, m);
      expect(tester.takeException(), isNull);
    }
  });
}
