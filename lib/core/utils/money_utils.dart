import 'package:intl/intl.dart';
import '../config/app_config.dart';

/// Decimal-safe integer paise arithmetic to prevent floating-point drift
/// in monthly/yearly Profit & Loss totals.
class MoneyUtils {
  static final NumberFormat _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: AppConfig.currencySymbol,
    decimalDigits: 2,
  );

  /// Convert rupees (e.g. 1.25 or 4500.50) to integer paise (125 or 450050).
  /// Uses round-half-up style rounding.
  static int rupeesToPaise(double rupees) {
    return (rupees * 100.0).round();
  }

  /// Convert integer paise back to double rupees for display only.
  static double paiseToRupees(int paise) => paise / 100.0;

  /// Format integer paise as Indian currency string (e.g. ₹4,500.00).
  static String formatPaise(int paise) => _inrFormat.format(paise / 100.0);

  /// Production calculation (EXACT formula from Document v2.1):
  ///   Final Stitch = Total Stitch / 1,000
  ///   Amount       = Final Stitch × Rate
  ///   Final Amount = Heads × Amount
  ///
  /// Uses integer math internally so totals never drift by ₹0.01–₹10.
  static ProductionCalculationResult calculateProduction({
    required int totalStitch,
    required int ratePaise,
    required int heads,
    int discountPaise = 0,
    int rejectionPaise = 0,
  }) {
    final safeStitch = totalStitch < 0 ? 0 : totalStitch;
    final safeRate = ratePaise < 0 ? 0 : ratePaise;
    final safeHeads = heads < 0 ? 0 : heads;
    final safeDiscount = discountPaise < 0 ? 0 : discountPaise;
    final safeRejection = rejectionPaise < 0 ? 0 : rejectionPaise;

    final double finalStitch = safeStitch / 1000.0;
    // (totalStitch * ratePaise) / 1000, rounded to nearest paise
    final int amountPerHeadPaise = ((safeStitch * safeRate) + 500) ~/ 1000;
    final int finalAmountPaise = amountPerHeadPaise * safeHeads;
    final int adjustedRevenuePaise =
        finalAmountPaise - safeDiscount - safeRejection;

    return ProductionCalculationResult(
      totalStitch: safeStitch,
      finalStitch: finalStitch,
      ratePaise: safeRate,
      heads: safeHeads,
      amountPerHeadPaise: amountPerHeadPaise,
      finalAmountPaise: finalAmountPaise,
      discountPaise: safeDiscount,
      rejectionPaise: safeRejection,
      adjustedRevenuePaise: adjustedRevenuePaise,
    );
  }
}

class ProductionCalculationResult {
  final int totalStitch;
  final double finalStitch;
  final int ratePaise;
  final int heads;
  final int amountPerHeadPaise;
  final int finalAmountPaise;
  final int discountPaise;
  final int rejectionPaise;
  final int adjustedRevenuePaise;

  const ProductionCalculationResult({
    required this.totalStitch,
    required this.finalStitch,
    required this.ratePaise,
    required this.heads,
    required this.amountPerHeadPaise,
    required this.finalAmountPaise,
    required this.discountPaise,
    required this.rejectionPaise,
    required this.adjustedRevenuePaise,
  });

  /// Human-readable breakdown for UI ("sirf final amount nahi, poora explanation").
  String get explanationText {
    final finalStitchStr = finalStitch.toStringAsFixed(2);
    final rateStr = (ratePaise / 100.0).toStringAsFixed(2);
    final amtStr = MoneyUtils.formatPaise(amountPerHeadPaise);
    final finalStr = MoneyUtils.formatPaise(finalAmountPaise);
    return 'Final Stitch: $totalStitch ÷ 1,000 = $finalStitchStr\n'
        'Amount (1 Head): $finalStitchStr × $rateStr = $amtStr\n'
        'Final Amount: $heads Heads × $amtStr = $finalStr';
  }
}

