import 'package:embroidery_pro/core/utils/date_utils.dart';
import 'package:embroidery_pro/core/utils/inventory_formulas.dart';
import 'package:embroidery_pro/core/utils/money_utils.dart';
import 'package:embroidery_pro/services/inventory/monthly_cycle_service.dart';
import 'package:embroidery_pro/ui/widgets/app_data_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Production calculation matches Document v2.1 formula exactly', () {
    final res = MoneyUtils.calculateProduction(
      totalStitch: 300000,
      ratePaise: MoneyUtils.rupeesToPaise(1.25),
      heads: 12,
    );
    expect(res.finalStitch, 300.0);
    expect(res.amountPerHeadPaise, 37500); // ₹375.00
    expect(res.finalAmountPaise, 450000); // ₹4,500.00
    expect(res.adjustedRevenuePaise, 450000);
  });

  test('Rejection and discount reduce adjusted P&L revenue cleanly', () {
    final res = MoneyUtils.calculateProduction(
      totalStitch: 300000,
      ratePaise: 125,
      heads: 12,
      discountPaise: 10000, // ₹100.00
      rejectionPaise: 5000, // ₹50.00
    );
    expect(res.adjustedRevenuePaise, 435000); // ₹4,350.00
  });

  test('Indian Financial Year key resolves properly (Apr–Mar)', () {
    expect(AppDateUtils.financialYearKey(DateTime(2026, 12, 28)), 'FY2026-27');
    expect(AppDateUtils.financialYearKey(DateTime(2026, 3, 31)), 'FY2025-26');
  });

  test('AppDataTable.computeSlice never causes RangeError on empty or shrinking lists', () {
    final empty = AppDataTable.computeSlice(totalItems: 0, requestedPage: 5, rowsPerPage: 10);
    expect(empty.safePage, 0);
    expect(empty.start, 0);
    expect(empty.end, 0);
    expect(empty.totalPages, 1);

    final overflowPage = AppDataTable.computeSlice(totalItems: 13, requestedPage: 99, rowsPerPage: 10);
    expect(overflowPage.safePage, 1);
    expect(overflowPage.start, 10);
    expect(overflowPage.end, 13);
    expect(overflowPage.totalPages, 2);
  });

  test('Part 1 InventoryFormulas match OM MAVTAR STOCK Excel without bugs', () {
    final office = InventoryFormulas.officeInventory(
      openingStock: 100,
      freshInward: 50,
      returnInward: 10,
      outwardSales: 40,
    );
    expect(office, 120);

    final avg = InventoryFormulas.avgSalePerDay(90);
    expect(avg, 3.0);

    final age = InventoryFormulas.stockAgeDays(
      officeInventory: office,
      avgSalePerDay: avg,
    );
    expect(age, 40);

    expect(
      InventoryFormulas.stockAgeDays(officeInventory: 10, avgSalePerDay: 0),
      isNull,
    );

    final lead = InventoryFormulas.totalLeadDays(
      fabricLeadDays: 10,
      workLeadDays: 10,
      silaiLeadDays: 10,
    );
    expect(lead, 30);

    final pReq = InventoryFormulas.productionRequirement(
      leadDays: lead,
      avgSalePerDay: avg,
      officeInventory: office,
      silaiPending: 20,
      embPending: 10,
    );
    // (30 * 3) - 120 - 20 - 10 = -60 (enough stock!)
    expect(pReq, -60.0);

    expect(InventoryFormulas.silaiPending(givenQty: 100, totalLotsReceived: 65), 35);
    expect(InventoryFormulas.embPending(issueQty: 150, receivedQty: 120), 30);
    expect(
      InventoryFormulas.exactDaysElapsed(
        DateTime(2026, 12, 1),
        asOf: DateTime(2026, 12, 28),
      ),
      27,
    );
  });

  test('MonthlyCycleService formats Dec, 2026 / Jan, 2027 & year rollover cleanly', () {
    expect(MonthlyCycleService.formatPeriodLabel(2026, 12), 'Dec, 2026');
    expect(MonthlyCycleService.formatPeriodLabel(2027, 1), 'Jan, 2027');
    expect(MonthlyCycleService.formatPeriodKey(2026, 12), '2026-12');
    expect(MonthlyCycleService.formatPeriodKey(2027, 1), '2027-01');
    final next = MonthlyCycleService.nextMonth(2026, 12);
    expect(next.year, 2027);
    expect(next.month, 1);
  });
}
