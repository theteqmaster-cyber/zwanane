import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/models/inflow_model.dart';
import 'package:zwanane/core/models/grocery_model.dart';
import 'package:zwanane/core/models/wardrobe_model.dart';
import 'package:zwanane/core/models/wishlist_model.dart';
import 'package:zwanane/core/models/investment_model.dart';

void main() {
  group('Federal Reserve Domain Models in Zwanane', () {
    test('InflowItem serialization and copyWith', () {
      final now = DateTime.now();
      final item = InflowItem(
        id: 'inflow-1',
        title: 'Salary',
        amount: 2500.0,
        category: 'Salary & Wages',
        date: now,
        createdAt: now,
        updatedAt: now,
      );

      final map = item.toMap();
      final restored = InflowItem.fromMap(map);

      expect(restored.id, 'inflow-1');
      expect(restored.title, 'Salary');
      expect(restored.amount, 2500.0);
    });

    test('GroceryItem effective cost calculation', () {
      final now = DateTime.now();
      final item = GroceryItem(
        id: 'grocery-1',
        name: 'Fresh Milk',
        category: 'Dairy & Eggs',
        quantity: 2,
        unit: 'litres',
        estimatedPrice: 4.50,
        actualPrice: 4.20,
        isBought: true,
        createdAt: now,
        updatedAt: now,
      );

      expect(item.effectiveCost, 4.20);
    });

    test('WardrobeItem cost-per-wear logic', () {
      final now = DateTime.now();
      final blazer = WardrobeItem(
        id: 'wardrobe-1',
        name: 'Wool Blazer',
        category: 'Suits & Formalwear',
        price: 150.0,
        purchaseDate: now,
        wearCount: 5,
        createdAt: now,
        updatedAt: now,
      );

      expect(blazer.costPerWear, 30.0); // 150 / 5
    });

    test('WishlistItem impulse cool-off logic', () {
      final now = DateTime.now();
      final target = WishlistItem(
        id: 'wish-1',
        name: 'Headphones',
        targetPrice: 200.0,
        savedAmount: 50.0,
        coolOffStart: now,
        createdAt: now,
        updatedAt: now,
      );

      expect(target.savingsProgress, 0.25);
      expect(target.coolOffDaysRemaining, 30);
      expect(target.isCoolOffPassed, false);
    });

    test('InvestmentAsset ROI and profit/loss', () {
      final now = DateTime.now();
      final stock = InvestmentAsset(
        id: 'inv-1',
        name: 'Tech Index',
        assetClass: 'Equities & Stocks',
        initialCost: 1000.0,
        currentValue: 1250.0,
        purchaseDate: now,
        createdAt: now,
        updatedAt: now,
      );

      expect(stock.profitOrLoss, 250.0);
      expect(stock.roiPercentage, 25.0);
      expect(stock.isProfitable, true);
    });
  });
}
