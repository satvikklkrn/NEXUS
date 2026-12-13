import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/services/report_export_service.dart';
import '../../domain/services/reports_service.dart';
import '../state/workspace_controller.dart';
import '../widgets/analytics_charts.dart';
import '../widgets/cashflow_chart.dart';
import '../widgets/fintech_widgets.dart';
import '../widgets/payment_reminder_dialog.dart';

enum ReportCategory {
  sales('Sales'),
  cashflow('Cashflow'),
  creditLedger('Credit Ledger'),
  customerOutstanding('Customer Outstanding'),
  paymentCollection('Payment Collection'),
  inventory('Inventory'),
  lowStock('Low Stock'),
  transactionHistory('Transaction History');

  const ReportCategory(this.label);
  final String label;
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ReportExportService _exporter = const ReportExportService();

  ReportCategory _category = ReportCategory.sales;
  ReportDatePreset _preset = ReportDatePreset.thisMonth;
  DateTime _selectedDailyDate = DateTime.now();
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _customStart;
  DateTime? _customEnd;
  String _customerQuery = '';
  bool _onlyWithBalance = true;

  bool _loading = false;
  String? _error;
  DailyBusinessReport? _dailyReport;
  MonthlyBusinessReport? _monthlyReport;
  InventoryReport? _inventoryReport;
  List<TrendDataPoint> _trendPoints = [];
  List<Customer> _outstandingCustomers = [];
  List<LocalTransaction> _scopedTransactions = [];

  ReportsService get _service => ReportsService(widget.workspace.database);

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_onWorkspaceChanged);
    _loadReports();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_onWorkspaceChanged);
    super.dispose();
  }

  void _onWorkspaceChanged() {
    if (mounted) _loadReports();
  }

  ReportDateRange get _activeRange => ReportDateRange.fromPreset(
        _preset,
        customStart: _customStart,
        customEnd: _customEnd,
      );

  Future<void> _loadReports() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final range = _activeRange;
      final daily = await _service.getDailyReport(_selectedDailyDate);
      final monthly = await _service.getMonthlyReport(
        _selectedMonth.year,
        _selectedMonth.month,
      );
      final inventory = await _service.getInventoryReport(range: range);
      final trend = await _service.getDailyTrend(range);
      final customers = await _service.getCustomerOutstandingReport(
        query: _customerQuery,
        onlyWithBalance: _onlyWithBalance,
      );
      final allTxs = await widget.workspace.database.transactions.getAll();
      final scoped = allTxs.where((t) => range.containsUtc(t.timestamp)).toList();

      if (!mounted) return;
      setState(() {
        _dailyReport = daily;
        _monthlyReport = monthly;
        _inventoryReport = inventory;
        _trendPoints = trend;
        _outstandingCustomers = customers;
        _scopedTransactions = scoped;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: DateTimeRange(
        start: _customStart ?? now.subtract(const Duration(days: 6)),
        end: _customEnd ?? now,
      ),
    );
    if (picked == null) return;
    setState(() {
      _preset = ReportDatePreset.custom;
      _customStart = picked.start;
      _customEnd = picked.end;
    });
    await _loadReports();
  }

  Future<void> _pickDailyDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDailyDate,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() => _selectedDailyDate = picked);
    await _loadReports();
  }

  void _shiftMonth(int delta) {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + delta);
    });
    _loadReports();
  }

  ReportExportTable _buildExportTable() {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final range = _activeRange;

    if (_category == ReportCategory.customerOutstanding ||
        _category == ReportCategory.creditLedger) {
      return ReportExportTable(
        title: _category.label,
        dateRangeLabel: range.label,
        summaryPairs: [
          ('Customers Listed', '${_outstandingCustomers.length}'),
          (
            'Total Outstanding',
            currency.format(
              _outstandingCustomers.fold<double>(
                0.0,
                (s, c) => s + c.outstandingBalance,
              ),
            ),
          ),
        ],
        headers: const ['Customer', 'Phone', 'Total Credit', 'Total Paid', 'Outstanding'],
        rows: _outstandingCustomers
            .map(
              (c) => [
                c.name,
                c.phone,
                currency.format(c.totalCreditGiven),
                currency.format(c.totalPaid),
                currency.format(c.outstandingBalance),
              ],
            )
            .toList(),
      );
    }

    if (_category == ReportCategory.inventory || _category == ReportCategory.lowStock) {
      final inv = _inventoryReport;
      final list = _category == ReportCategory.lowStock
          ? (inv?.lowStockProducts ?? [])
          : widget.workspace.products;
      return ReportExportTable(
        title: _category.label,
        dateRangeLabel: range.label,
        summaryPairs: [
          ('Products', '${list.length}'),
          (
            'Cost Valuation',
            inv?.costValuation != null
                ? currency.format(inv!.costValuation)
                : 'Cost data unavailable',
          ),
        ],
        headers: const ['Product', 'SKU', 'Category', 'Stock', 'Threshold', 'Selling Price'],
        rows: list
            .map(
              (p) => [
                p.name,
                p.sku,
                p.category,
                '${p.stockQty} ${p.unit}',
                '${p.lowStockThreshold}',
                currency.format(p.sellingPrice),
              ],
            )
            .toList(),
      );
    }

    return ReportExportTable(
      title: _category.label,
      dateRangeLabel: range.label,
      summaryPairs: [
        ('Transactions', '${_scopedTransactions.length}'),
        (
          'Total Sales',
          currency.format(_monthlyReport?.totalSales ?? widget.workspace.totalSales),
        ),
        (
          'Payments Collected',
          currency.format(
            _monthlyReport?.totalPaymentsCollected ??
                widget.workspace.totalPaymentsCollected,
          ),
        ),
      ],
      headers: const ['Timestamp', 'Customer/Item', 'Type', 'Method', 'Total', 'Paid'],
      rows: _scopedTransactions
          .map(
            (t) => [
              DateFormat('yyyy-MM-dd HH:mm').format(t.timestamp.toLocal()),
              t.customerName,
              t.txType.label,
              t.paymentMethod.toUpperCase(),
              currency.format(t.totalAmount),
              currency.format(t.paymentAmount),
            ],
          )
          .toList(),
    );
  }

  Future<void> _exportCsv() async {
    final table = _buildExportTable();
    try {
      await _exporter.shareCsv(
        table,
        'vyapora_${_category.name}_${DateTime.now().millisecondsSinceEpoch}.csv',
      );
    } catch (_) {
      final csv = _exporter.buildCsv(table);
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('CSV report copied to clipboard.')),
      );
    }
  }

  Future<void> _exportPdf() async {
    final table = _buildExportTable();
    try {
      await _exporter.sharePdf(
        table,
        'vyapora_${_category.name}_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF generated (${e.toString()})')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final daily = _dailyReport;
    final monthly = _monthlyReport;
    final inv = _inventoryReport;
    final pendingCount = widget.workspace.outboxPendingCount +
        widget.workspace.outboxFailedCount;

    return SingleChildScrollView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: strings.t('reports_title'),
            subtitle: strings.t('reports_sub'),
            trailing: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _exportCsv,
                  icon: const Icon(Icons.table_chart_outlined, size: 17),
                  label: const Text('Export CSV'),
                ),
                FilledButton.icon(
                  onPressed: _exportPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (pendingCount > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: VyaPoraTheme.warningAmber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: VyaPoraTheme.warningAmber.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.sync_problem_rounded,
                    size: 18,
                    color: VyaPoraTheme.warningAmber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Report includes $pendingCount local pending operation(s) not yet synchronized to the cloud.',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          // Category selector
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ReportCategory.values
                  .map(
                    (cat) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(cat.label),
                        selected: _category == cat,
                        onSelected: (_) => setState(() => _category = cat),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),

          // Date filters
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: ReportDatePreset.values.map((p) {
              return FilterChip(
                label: Text(p.label),
                selected: _preset == p,
                onSelected: (_) {
                  if (p == ReportDatePreset.custom) {
                    _pickCustomRange();
                  } else {
                    setState(() => _preset = p);
                    _loadReports();
                  }
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Error loading reports: $_error'),
              ),
            )
          else if (_loading && daily == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            // Daily & Monthly Business Report Cards
            if (_category == ReportCategory.sales ||
                _category == ReportCategory.cashflow ||
                _category == ReportCategory.paymentCollection) ...[
              _DailyReportCard(
                report: daily!,
                currency: currency,
                onPickDate: _pickDailyDate,
              ),
              const SizedBox(height: 16),
              _MonthlyReportCard(
                report: monthly!,
                currency: currency,
                onPrevMonth: () => _shiftMonth(-1),
                onNextMonth: () => _shiftMonth(1),
              ),
              const SizedBox(height: 16),
              if (widget.isDesktop)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: SalesAndCollectionTrendChart(points: _trendPoints),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 2,
                      child: CashflowChart(
                        sales: monthly.totalSales,
                        expenses: 0.0,
                        creditOutstanding: monthly.outstandingCredit,
                      ),
                    ),
                  ],
                )
              else ...[
                SalesAndCollectionTrendChart(points: _trendPoints),
                const SizedBox(height: 16),
                CashflowChart(
                  sales: monthly.totalSales,
                  expenses: 0.0,
                  creditOutstanding: monthly.outstandingCredit,
                ),
              ],
            ],

            if (_category == ReportCategory.customerOutstanding ||
                _category == ReportCategory.creditLedger) ...[
              CustomerCreditBarChart(customers: _outstandingCustomers),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(
                        title: 'Customer Outstanding & Payment Reminders',
                        subtitle: 'Sorted by highest outstanding balance',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: widget.isDesktop ? 320 : double.infinity,
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'Search customer name or phone...',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onChanged: (v) {
                                _customerQuery = v;
                                _loadReports();
                              },
                            ),
                          ),
                          FilterChip(
                            label: const Text('With Balance Only'),
                            selected: _onlyWithBalance,
                            onSelected: (v) {
                              setState(() => _onlyWithBalance = v);
                              _loadReports();
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_outstandingCustomers.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text('No matching customers with outstanding balances.'),
                          ),
                        )
                      else
                        ..._outstandingCustomers.map(
                          (c) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              c.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${c.phone} • Credit: ${currency.format(c.totalCreditGiven)} • Paid: ${currency.format(c.totalPaid)}\nLast activity: ${DateFormat.yMMMd().format(c.lastActivityAt.toLocal())}',
                            ),
                            isThreeLine: true,
                            trailing: Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  currency.format(c.outstandingBalance),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: c.outstandingBalance > 0
                                        ? VyaPoraTheme.warningAmber
                                        : VyaPoraTheme.accentTeal,
                                  ),
                                ),
                                if (c.outstandingBalance > 0)
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (_) => PaymentReminderDialog(
                                          customer: c,
                                          merchantName:
                                              widget.workspace.settings.businessName,
                                          upiId: widget.workspace.settings.upiId,
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.message_outlined, size: 16),
                                    label: const Text('Remind'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],

            if (_category == ReportCategory.inventory ||
                _category == ReportCategory.lowStock) ...[
              InventoryOverviewBarChart(products: widget.workspace.products),
              const SizedBox(height: 16),
              _InventoryReportCard(
                report: inv!,
                products: _category == ReportCategory.lowStock
                    ? inv.lowStockProducts
                    : widget.workspace.products,
                currency: currency,
              ),
            ],

            if (_category == ReportCategory.transactionHistory)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: 'Scoped Transaction History (${_scopedTransactions.length})',
                        subtitle: 'Range: ${_activeRange.label}',
                      ),
                      const SizedBox(height: 10),
                      if (_scopedTransactions.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text('No transactions in the selected date range.'),
                          ),
                        )
                      else
                        ..._scopedTransactions.map(
                          (t) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              t.customerName,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${t.txType.label} • ${t.paymentMethod.toUpperCase()} • ${DateFormat.yMMMd().add_jm().format(t.timestamp.toLocal())}',
                            ),
                            trailing: Text(
                              currency.format(
                                t.txType == LocalTxType.payment
                                    ? t.paymentAmount
                                    : t.totalAmount,
                              ),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _DailyReportCard extends StatelessWidget {
  const _DailyReportCard({
    required this.report,
    required this.currency,
    required this.onPickDate,
  });

  final DailyBusinessReport report;
  final NumberFormat currency;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title:
                  'Daily Business Report • ${DateFormat.yMMMd().format(report.date)}',
              subtitle: 'Sales are clearly separated from actual money collected',
              trailing: OutlinedButton.icon(
                onPressed: onPickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: const Text('Change Date'),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MiniStat('Total Sales', currency.format(report.totalSales)),
                _MiniStat('Cash Sales', currency.format(report.cashSales)),
                _MiniStat('Credit Sales', currency.format(report.creditSales)),
                _MiniStat(
                  'Payments Received',
                  currency.format(report.paymentsReceived),
                  highlight: true,
                ),
                _MiniStat('Transactions', '${report.transactionCount}'),
                _MiniStat('Customers Served', '${report.customersServed}'),
                _MiniStat('Products Sold', '${report.productsSold}'),
                _MiniStat('Stock Adjustments', '${report.stockAdjustments}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyReportCard extends StatelessWidget {
  const _MonthlyReportCard({
    required this.report,
    required this.currency,
    required this.onPrevMonth,
    required this.onNextMonth,
  });

  final MonthlyBusinessReport report;
  final NumberFormat currency;
  final VoidCallback onPrevMonth;
  final VoidCallback onNextMonth;

  @override
  Widget build(BuildContext context) {
    final monthLabel =
        DateFormat.yMMMM().format(DateTime(report.year, report.month));
    final changeText = report.salesChangePercent != null
        ? '${report.salesChangePercent! >= 0 ? '+' : ''}${report.salesChangePercent!.toStringAsFixed(1)}% vs prev month'
        : 'No previous-month baseline';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: 'Monthly Business Report • $monthLabel',
              subtitle: changeText,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous Month',
                    onPressed: onPrevMonth,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next Month',
                    onPressed: onNextMonth,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MiniStat('Total Sales', currency.format(report.totalSales)),
                _MiniStat('Cash Sales', currency.format(report.cashSales)),
                _MiniStat('Credit Sales', currency.format(report.creditSales)),
                _MiniStat(
                  'Payments Collected',
                  currency.format(report.totalPaymentsCollected),
                  highlight: true,
                ),
                _MiniStat('Sales Count', '${report.salesCount}'),
                _MiniStat('Payments Count', '${report.paymentsCount}'),
                _MiniStat('Low-Stock SKUs', '${report.lowStockProducts.length}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InventoryReportCard extends StatelessWidget {
  const _InventoryReportCard({
    required this.report,
    required this.products,
    required this.currency,
  });

  final InventoryReport report;
  final List<Product> products;
  final NumberFormat currency;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: 'Inventory Valuation & Stock Report',
              subtitle: report.costValuation != null
                  ? 'Cost valuation (${report.costedProductCount}/${report.totalProducts} SKUs with cost)'
                  : 'Purchase cost unavailable — valuation not estimated',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MiniStat('Total Products', '${report.totalProducts}'),
                _MiniStat(
                  'Cost Valuation',
                  report.costValuation != null
                      ? currency.format(report.costValuation)
                      : 'Unavailable',
                ),
                _MiniStat('Low Stock', '${report.lowStockProducts.length}'),
                _MiniStat('Out of Stock', '${report.outOfStockProducts.length}'),
                _MiniStat('Additions', '${report.stockAdditionsCount}'),
                _MiniStat('Reductions', '${report.stockReductionsCount}'),
              ],
            ),
            const SizedBox(height: 16),
            if (products.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text('No products match this report.')),
              )
            else
              ...products.map(
                (p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${p.sku} • Threshold: ${p.lowStockThreshold} ${p.unit} • Sell: ${currency.format(p.sellingPrice)}',
                  ),
                  trailing: Text(
                    '${p.stockQty} ${p.unit}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: p.isLowStock
                          ? VyaPoraTheme.dangerRed
                          : VyaPoraTheme.accentTeal,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value, {this.highlight = false});

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? VyaPoraTheme.accentTeal.withValues(alpha: 0.08)
            : VyaPoraTheme.surfaceBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight
              ? VyaPoraTheme.accentTeal.withValues(alpha: 0.3)
              : VyaPoraTheme.borderGrey,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: VyaPoraTheme.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: highlight
                  ? VyaPoraTheme.accentTeal
                  : VyaPoraTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
