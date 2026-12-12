/// سياسات المخزون والتكلفة: متوسط التكلفة المرجّح، التحقق من الكميات، وبادئات الباركود.
library;

import '../../core/utils/money.dart';
import '../../core/utils/barcode_utils.dart';
import '../entities/models.dart';

class InventoryPolicy {
  /// متوسط التكلفة المرجّح بعد استلام كمية جديدة بسعر جديد.
  ///
  /// نصيحة محاسبية: إذا كان المخزون الحالي صفرًا أو سالبًا، تُستخدم التكلفة
  /// الجديدة مباشرة (لا معنى لمتوسط بمخزون سالب).
  static Money weightedAverageCost({
    required Money currentCost,
    required Qty currentQty,
    required Qty incomingQty,
    required Money incomingUnitCost,
  }) {
    final existing = currentQty.milli > 0 ? currentQty.milli : 0;
    final incoming = incomingQty.milli;
    if (existing <= 0) return incomingUnitCost;
    if (incoming <= 0) return currentCost;
    final totalValue = currentCost.cents * existing + incomingUnitCost.cents * incoming;
    final totalQty = existing + incoming;
    return Money((totalValue / totalQty).round());
  }

  /// هل يمكن صرف كمية من المخزون؟
  static bool canTake({
    required Product product,
    required Qty requested,
    bool allowNegativeStock = false,
  }) {
    if (allowNegativeStock || product.allowSellWithoutStock) return true;
    return requested.milli <= product.stockQty.milli;
  }

  /// تطبيق التسوية إلى كمية جرد فعلية -> الفرق.
  static Qty adjustmentDelta(Product product, Qty countedQty) =>
      countedQty - product.stockQty;

  /// اقتراح باركود داخلي: إن كان للمنتج باركود لا نغيّر، وإلا نولّد تسلسليًا.
  static String? ensureInternalBarcode({required Product product, required int nextSequence}) {
    if (product.barcode != null && product.barcode!.trim().isNotEmpty) {
      return product.internalBarcode; // لا داعي لباركود داخلي
    }
    return product.internalBarcode ?? BarcodeUtils.internalBarcodeFromSequence(nextSequence);
  }

  /// الحالة النصية للمنتج (لأغراض التنبيهات).
  static String stockLabel(Product p) {
    if (p.isOutOfStock) return 'نفد المخزون';
    if (p.isLowStock) return 'مخزون منخفض';
    return 'متوفر';
  }
}
