import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/services/reports_service.dart';

class SalesAndCollectionTrendChart extends StatelessWidget {
  const SalesAndCollectionTrendChart({
    super.key,
    required this.points,
    this.title = 'Sales vs Payments Collected Trend',
  });

  final List<TrendDataPoint> points;
  final String title;

  @override
  Widget build(BuildContext context) {
    final hasData = points.any((p) => p.sales > 0 || p.paymentsReceived > 0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Teal: Total Sales • Navy: Payments Received',
              style: TextStyle(fontSize: 12, color: VyaPoraTheme.textMuted),
            ),
            const SizedBox(height: 16),
            if (!hasData)
              const SizedBox(
                height: 180,
                child: Center(
                  child: Text(
                    'No sales or collection data in the selected range.',
                    style: TextStyle(color: VyaPoraTheme.textMuted),
                  ),
                ),
              )
            else
              SizedBox(
                height: 220,
                child: LineChart(
                  LineChartData(
                    minY: 0,
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: (points.length / 5).ceilToDouble().clamp(1, 10),
                          getTitlesWidget: (val, meta) {
                            final idx = val.toInt();
                            if (idx < 0 || idx >= points.length) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                points[idx].label,
                                style: const TextStyle(fontSize: 10.5),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipItems: (spots) => spots
                            .map(
                              (s) => LineTooltipItem(
                                '${s.barIndex == 0 ? 'Sales' : 'Collected'}: ₹${s.y.toStringAsFixed(0)}',
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < points.length; i++)
                            FlSpot(i.toDouble(), points[i].sales),
                        ],
                        isCurved: true,
                        color: VyaPoraTheme.accentTeal,
                        barWidth: 3,
                        dotData: const FlDotData(show: false),
                      ),
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < points.length; i++)
                            FlSpot(i.toDouble(), points[i].paymentsReceived),
                        ],
                        isCurved: true,
                        color: VyaPoraTheme.primaryNavy,
                        barWidth: 2.5,
                        dotData: const FlDotData(show: false),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class CustomerCreditBarChart extends StatelessWidget {
  const CustomerCreditBarChart({
    super.key,
    required this.customers,
  });

  final List<Customer> customers;

  @override
  Widget build(BuildContext context) {
    final top = customers.where((c) => c.outstandingBalance > 0).take(6).toList();
    final maxVal = top.isEmpty
        ? 100.0
        : top.map((c) => c.outstandingBalance).reduce((a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Outstanding Credit by Customer',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            if (top.isEmpty)
              const SizedBox(
                height: 180,
                child: Center(
                  child: Text(
                    'All customer accounts are settled.',
                    style: TextStyle(color: VyaPoraTheme.textMuted),
                  ),
                ),
              )
            else
              SizedBox(
                height: 220,
                child: BarChart(
                  BarChartData(
                    maxY: maxVal * 1.2,
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (v, _) {
                            final idx = v.toInt();
                            if (idx < 0 || idx >= top.length) {
                              return const SizedBox.shrink();
                            }
                            final name = top[idx].name;
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                name.length > 8 ? '${name.substring(0, 7)}…' : name,
                                style: const TextStyle(fontSize: 10.5),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < top.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: top[i].outstandingBalance,
                              width: 22,
                              color: VyaPoraTheme.warningAmber,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InventoryOverviewBarChart extends StatelessWidget {
  const InventoryOverviewBarChart({
    super.key,
    required this.products,
  });

  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    final top = products.take(6).toList();
    final maxVal = top.isEmpty
        ? 10.0
        : top
            .map((p) => p.stockQty.toDouble())
            .reduce((a, b) => a > b ? a : b)
            .clamp(5.0, double.infinity);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Current Inventory Stock Levels',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            if (top.isEmpty)
              const SizedBox(
                height: 180,
                child: Center(
                  child: Text(
                    'No inventory products added yet.',
                    style: TextStyle(color: VyaPoraTheme.textMuted),
                  ),
                ),
              )
            else
              SizedBox(
                height: 220,
                child: BarChart(
                  BarChartData(
                    maxY: maxVal * 1.2,
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (v, _) {
                            final idx = v.toInt();
                            if (idx < 0 || idx >= top.length) {
                              return const SizedBox.shrink();
                            }
                            final name = top[idx].name;
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                name.length > 8 ? '${name.substring(0, 7)}…' : name,
                                style: const TextStyle(fontSize: 10.5),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < top.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: top[i].stockQty.toDouble(),
                              width: 22,
                              color: top[i].isLowStock
                                  ? VyaPoraTheme.dangerRed
                                  : VyaPoraTheme.primaryNavy,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

