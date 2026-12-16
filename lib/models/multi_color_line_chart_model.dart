import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:omnifit_front/models/phase_defs.dart';

/// RMSSD 시간 경과의 점이 덮는 창 (클라이언트 utils/ecg/feature_extraction.py
/// whole() 과 같은 값): 점 i 는 녹화의 [10·i 초, 10·i + 300 초) 구간, 즉 5분
/// 창을 10초씩 밀며 구한 RMSSD 다. 녹화의 0분은 첫 마커이고 trigger 경계와
/// 같은 시간축이다. 다만 trigger 의 마지막 값은 원본 파일의 길이(분, 내림)라
/// 첫 마커 앞 몇 초까지 들어 있다(main.py finalize_trigger).
const double kRmssdWindowMinutes = 5.0;
const double kRmssdStepMinutes = 10.0 / 60.0;

/// 점 i 의 시각(분) — 그 창의 가운데. 첫 점은 2.5분, 그 뒤로 10초 간격이다.
double rmssdPointMinutes(int i) =>
    kRmssdWindowMinutes / 2 + i * kRmssdStepMinutes;

/// [boundaries](오름차순 경계) 에서 시각 [x] 가 든 구간의 번호. 첫 경계 앞은
/// 첫 구간, 마지막 경계 뒤는 마지막 구간으로 친다.
int segmentAt(double x, List<double> boundaries) {
  int s = 0;
  for (int k = 1; k < boundaries.length - 1; k++) {
    if (x >= boundaries[k]) s = k;
  }
  return s;
}

class MultiColorLineChartModel {
  List<ChartData> dataList;
  List<double> intervalX;
  double intervalY;
  double minX;
  double minY;
  double maxX;
  double maxY;

  MultiColorLineChartModel({
    required this.dataList,
    required this.intervalX,
    required this.intervalY,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY
  });

  /// RMSSD 점 목록 -> 그래프. 점 i 는 실제 시각 rmssdPointMinutes(i) 에 놓이고,
  /// 그 시각이 든 phase 의 색을 받는다.
  ///
  /// 예전에는 점을 phase 마다 같은 개수로 나눠 각 phase 의 처음부터 끝까지
  /// 펼쳤다. phase 길이가 다르면(9-phase 의 마지막 회복은 3분, 앞 phase 는
  /// 8분 등) 곡선이 시간축에서 늘어나거나 줄고, 색이 실제 phase 와 어긋났다.
  /// 5분 창이라 첫 점은 2.5분, 마지막 점은 녹화 끝 2.5분 전이다 — 곡선이 축의
  /// 양 끝에 닿지 않는 것이 맞다. 값이 없는 점(null 등)은 빈 점으로 두어 선이
  /// 그 자리에서 끊긴다(그림에 없는 선을 긋지 않는다).
  factory MultiColorLineChartModel.fromJson(List<dynamic> actualDataList, {required double finalAxisMaxX, required List<double> intervals}) {
    MultiColorLineChartModel empty() => MultiColorLineChartModel(
        dataList: [], intervalX: [], intervalY: 1, minX: 0, maxX: finalAxisMaxX, minY: 0, maxY: 1);
    if (actualDataList.isEmpty) {
      return empty();
    }

    // 6-phase 의 6번째, 9-phase 의 7~9번째 구간이 앞 구간과 같은 색으로 순환하지
    // 않도록 공용 팔레트(9색) 사용
    List<Color> colors = kSegmentColors;
    List<ChartData> dataList = [];

    double overallMinY = double.infinity;
    double overallMaxY = -double.infinity;

    // 경계가 10개를 넘으면(마커 10개 이상) 앞 9개 마커와 마지막 값(녹화 끝)만
    // 쓴다 — 구간은 9개까지다. 그 밖에는 받은 intervals 그대로다.
    // Trigger 정보가 없으면 finalAxisMaxX 기준 5등분 (phase 수를 알 수 없는 옛
    // 세션용 대체 동작이라 5 를 그대로 둔다)
    List<double> effectiveIntervals = phaseBoundaries(intervals);
    if (effectiveIntervals.length < 2) {
      effectiveIntervals = List.generate(6, (i) => finalAxisMaxX * i / 5);
    }

    double lastX = 0;
    int known = 0;
    for (int i = 0; i < actualDataList.length; i++) {
      final value = actualDataList[i];
      final double x = rmssdPointMinutes(i);
      final Color color = colors[segmentAt(x, effectiveIntervals) % colors.length];
      if (value is! num || !value.isFinite) {
        // 값이 없는 점(null 등): 빈 점(NaN)으로 둔다. 차트는 빈 점에서 선을 끊는다
        // (Syncfusion EmptyPointMode.gap, 기본값). 뒤 점들은 제 시각에 그대로다.
        dataList.add(ChartData(x, double.nan, color));
        continue;
      }
      final double y = value.toDouble();

      if (y < overallMinY) overallMinY = y;
      if (y > overallMaxY) overallMaxY = y;
      lastX = x;
      known++;

      dataList.add(ChartData(x, y, color));
    }
    if (known == 0) {
      return empty();
    }

    double intervalY = (overallMaxY > overallMinY) ? (overallMaxY - overallMinY) / 5.0 : 1;
    if (intervalY == 0) intervalY = 1;

    overallMinY -= intervalY;
    overallMaxY += intervalY;

    return MultiColorLineChartModel(
      dataList: dataList,
      intervalX: effectiveIntervals,
      intervalY: intervalY,
      minX: 0.0,
      // 축은 녹화 끝(마지막 경계)까지다. 점이 그보다 뒤에 있으면(경계 정보가
      // 없거나 녹화보다 짧을 때) 잘리지 않게 축을 늘린다.
      maxX: math.max(effectiveIntervals.last, lastX),
      minY: overallMinY,
      maxY: overallMaxY,
    );
  }
}

class ChartData {
  ChartData(this.x, this.y, this.lineColor);
  final double x;
  final double y;
  final Color lineColor;
}
