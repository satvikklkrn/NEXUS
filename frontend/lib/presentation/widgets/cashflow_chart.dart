import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/app_strings.dart';

class CashflowChart extends StatelessWidget {
  const CashflowChart({
    super.key,
    required this.sales,
    required this.expenses,
    required this.creditOutstanding,
  });

  final double sales;
  final double expenses;
  final double creditOutstanding;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final maxVal = [sales, expenses, creditOutstanding, 100.0]
        .reduce((a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.t('cashflow_overview'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 16),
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
                        getTitlesWidget: (value, meta) {
                          final labels = [
                            strings.t('sales_label'),
                            strings.t('expenses_label'),
                            strings.t('credit_due_label'),
                          ];
                          final idx = value.toInt();
                          if (idx < 0 || idx >= labels.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              labels[idx],
                              style: const TextStyle(fontSize: 12),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    _barGroup(0, sales, const Color(0xFF0D9488)),
                    _barGroup(1, expenses, const Color(0xFFDC2626)),
                    _barGroup(2, creditOutstanding, const Color(0xFFD97706)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  BarChartGroupData _barGroup(int x, double y, Color color) {
    return BarChartGroupData(
      x: x,
      barRods: [
        BarChartRodData(
          toY: y,
          width: 28,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          color: color,
        ),
      ],
    );
  }
}

