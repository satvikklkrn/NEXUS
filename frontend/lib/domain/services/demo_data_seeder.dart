import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';
import 'billing_service.dart';
import 'inventory_service.dart';
import 'payment_service.dart';

/// Seeds an isolated Hackathon demo store only if it is empty.
/// Never touches the real merchant database.
class DemoDataSeeder {
  const DemoDataSeeder();

  Future<void> seedIfEmpty(VyaporaDatabase demoDb) async {
    final existingCustomers = await demoDb.customers.getAll();
    if (existingCustomers.isNotEmpty) return;

    final inv = InventoryService(demoDb);
    final billing = BillingService(demoDb);
    final payment = PaymentService(demoDb);
    final now = DateTime.now();

    // 1. Seed 20 realistic customers with varied due dates for Collection tabs
    final customerSpecs = <(String, String, String, DateTime?, String)>[
      ('Asha Traders', '+91 98201 11223', 'MG Road, Hubballi', now.subtract(const Duration(days: 18)), 'Demo wholesale customer'),
      ('Kiran Patel', '+91 97654 33445', 'Vidyanagar', now.add(const Duration(days: 4)), 'Demo monthly khata'),
      ('Meera Enterprises', '+91 99112 77889', 'Station Road', now, 'Due today'),
      ('Sri Lakshmi Stores', '+91 98450 22110', 'Dharwad Main', now.subtract(const Duration(days: 22)), 'Regular kirana buyer'),
      ('Ganesh Super Mart', '+91 98801 44556', 'Keshwapur', now.subtract(const Duration(days: 3)), 'Weekly billing'),
      ('Nandini Dairy & Provisions', '+91 97412 66778', 'Gokul Road', now.add(const Duration(days: 2)), 'Morning supply'),
      ('Basava Agro Agency', '+91 99002 88990', 'APMC Yard', now.subtract(const Duration(days: 15)), 'Bulk grains'),
      ('Raghavendra Provision', '+91 94481 12345', 'Deshpande Nagar', now, 'Settlement today'),
      ('Annapurna Catering', '+91 96115 54321', 'Unkal Cross', now.add(const Duration(days: 6)), 'Event supplies'),
      ('Vijaya General Store', '+91 98440 77665', 'Old Hubballi', now.subtract(const Duration(days: 5)), 'Monthly account'),
      ('Suresh Kirana', '+91 97390 11234', 'Navanagar', now.add(const Duration(days: 1)), 'Cash & credit'),
      ('Mahalaxmi Traders', '+91 98862 99881', 'Bazar Peth', now.subtract(const Duration(days: 28)), 'Defaulter follow-up'),
      ('Prakash Tea & Snacks', '+91 94490 33221', 'Court Circle', now.add(const Duration(days: 5)), 'Daily milk & tea'),
      ('Shiva Parvati Mart', '+91 99801 55667', 'Akshay Park', now.subtract(const Duration(days: 2)), 'Pending balance'),
      ('Deepa Home Needs', '+91 97400 88776', 'Tolankere', now.add(const Duration(days: 7)), 'Household & FMCG'),
      ('Maheshwari Sweets', '+91 98455 66554', 'Broadway', now, 'Sugar & oil buyer'),
      ('Bharath Bakery', '+91 96320 44112', 'Shirur Park', now.subtract(const Duration(days: 12)), 'Flour & dairy'),
      ('Kamadhenu Hotel', '+91 99451 22334', 'PB Road', now.add(const Duration(days: 3)), 'Restaurant supply'),
      ('Omkar Super Bazaar', '+91 98807 77119', 'Sattur', now.subtract(const Duration(days: 7)), 'Retail partner'),
      ('Nirmala Provision', '+91 97422 99001', 'Koppikar Road', now.add(const Duration(days: 10)), 'New khata'),
    ];

    final customers = <Customer>[];
    for (final spec in customerSpecs) {
      customers.add(
        await demoDb.customers.add(
          name: spec.$1,
          phone: spec.$2,
          address: spec.$3,
          dueDate: spec.$4,
          notes: spec.$5,
        ),
      );
    }

    // 2. Seed 50 inventory products across 10 categories
    final productSpecs = <(String, String, String, double, double, int, int, String)>[
      ('Basmati Rice (25kg)', 'DEMO-R01', 'Grains', 1850.0, 1550.0, 80, 10, 'bag'),
      ('Sunflower Oil (1L)', 'DEMO-O12', 'Oils', 148.0, 125.0, 120, 15, 'bottle'),
      ('Toor Dal Premium (1kg)', 'DEMO-D04', 'Pulses', 165.0, 138.0, 95, 12, 'pack'),
      ('Sona Masoori Rice (25kg)', 'DEMO-004', 'Grains', 1420.0, 1210.0, 65, 10, 'bag'),
      ('Chakki Fresh Atta (10kg)', 'DEMO-005', 'Grains', 440.0, 380.0, 90, 15, 'bag'),
      ('Jowar Flour (5kg)', 'DEMO-006', 'Grains', 260.0, 215.0, 45, 8, 'bag'),
      ('Poha Thick (1kg)', 'DEMO-007', 'Grains', 68.0, 52.0, 75, 10, 'pack'),
      ('Rava Sooji (1kg)', 'DEMO-008', 'Grains', 62.0, 48.0, 60, 10, 'pack'),
      ('Moong Dal (1kg)', 'DEMO-009', 'Pulses', 142.0, 118.0, 70, 12, 'pack'),
      ('Chana Dal (1kg)', 'DEMO-010', 'Pulses', 110.0, 90.0, 85, 12, 'pack'),
      ('Urad Dal Whole (1kg)', 'DEMO-011', 'Pulses', 155.0, 130.0, 55, 10, 'pack'),
      ('Masoor Dal (1kg)', 'DEMO-012', 'Pulses', 120.0, 98.0, 65, 10, 'pack'),
      ('Kabuli Chana (1kg)', 'DEMO-013', 'Pulses', 148.0, 122.0, 50, 8, 'pack'),
      ('Groundnut Oil (5L)', 'DEMO-014', 'Oils', 920.0, 810.0, 35, 8, 'can'),
      ('Mustard Oil (1L)', 'DEMO-015', 'Oils', 175.0, 148.0, 50, 10, 'bottle'),
      ('Coconut Oil (500ml)', 'DEMO-016', 'Oils', 135.0, 110.0, 40, 8, 'bottle'),
      ('Pure Cow Ghee (500ml)', 'DEMO-017', 'Dairy', 360.0, 305.0, 45, 8, 'jar'),
      ('Toned Milk (500ml)', 'DEMO-018', 'Dairy', 28.0, 24.0, 150, 20, 'pack'),
      ('Salted Butter (100g)', 'DEMO-019', 'Dairy', 58.0, 49.0, 60, 10, 'pack'),
      ('Paneer Fresh (200g)', 'DEMO-020', 'Dairy', 95.0, 78.0, 40, 8, 'pack'),
      ('Curd Cup (400g)', 'DEMO-021', 'Dairy', 42.0, 35.0, 55, 10, 'cup'),
      ('Turmeric Powder (500g)', 'DEMO-022', 'Spices', 145.0, 115.0, 50, 10, 'pack'),
      ('Red Chilli Powder (500g)', 'DEMO-023', 'Spices', 195.0, 160.0, 48, 10, 'pack'),
      ('Coriander Powder (500g)', 'DEMO-024', 'Spices', 130.0, 102.0, 52, 10, 'pack'),
      ('Garam Masala (100g)', 'DEMO-025', 'Spices', 88.0, 68.0, 65, 12, 'box'),
      ('Cumin Seeds Jeera (200g)', 'DEMO-026', 'Spices', 135.0, 108.0, 45, 8, 'pack'),
      ('Mustard Seeds (500g)', 'DEMO-027', 'Spices', 75.0, 58.0, 50, 10, 'pack'),
      ('Iodized Salt (1kg)', 'DEMO-028', 'Spices', 28.0, 21.0, 140, 20, 'pack'),
      ('Refined Sugar (1kg)', 'DEMO-029', 'Grains', 48.0, 41.0, 160, 25, 'kg'),
      ('Organic Jaggery (1kg)', 'DEMO-030', 'Grains', 78.0, 62.0, 60, 10, 'kg'),
      ('Assam Leaf Tea (500g)', 'DEMO-031', 'Beverages', 240.0, 195.0, 55, 10, 'pack'),
      ('Filter Coffee Powder (200g)', 'DEMO-032', 'Beverages', 165.0, 135.0, 42, 8, 'pack'),
      ('Mango Juice (1L)', 'DEMO-033', 'Beverages', 110.0, 88.0, 60, 12, 'pack'),
      ('Mineral Water (1L Case)', 'DEMO-034', 'Beverages', 210.0, 165.0, 45, 8, 'box'),
      ('Cola Drink (2L)', 'DEMO-035', 'Beverages', 95.0, 78.0, 50, 10, 'bottle'),
      ('Cream Biscuits (100g)', 'DEMO-036', 'Snacks', 25.0, 19.0, 120, 20, 'pack'),
      ('Salted Potato Chips (50g)', 'DEMO-037', 'Snacks', 20.0, 15.0, 130, 25, 'pack'),
      ('Roasted Peanuts (200g)', 'DEMO-038', 'Snacks', 55.0, 42.0, 70, 12, 'pack'),
      ('Alu Bhujia Sev (400g)', 'DEMO-039', 'Snacks', 115.0, 92.0, 50, 10, 'pack'),
      ('Instant Noodles (4-Pack)', 'DEMO-040', 'Snacks', 60.0, 48.0, 85, 15, 'pack'),
      ('Bath Soap Herbal (125g)', 'DEMO-041', 'Personal Care', 45.0, 35.0, 90, 15, 'pcs'),
      ('Anti-Dandruff Shampoo (180ml)', 'DEMO-042', 'Personal Care', 165.0, 132.0, 40, 8, 'bottle'),
      ('Herbal Toothpaste (150g)', 'DEMO-043', 'Personal Care', 98.0, 76.0, 65, 12, 'box'),
      ('Hair Oil Almond (200ml)', 'DEMO-044', 'Personal Care', 140.0, 112.0, 6, 10, 'bottle'), // Low stock
      ('Detergent Powder (1kg)', 'DEMO-045', 'Household', 135.0, 108.0, 75, 12, 'pack'),
      ('Dishwash Liquid (500ml)', 'DEMO-046', 'Household', 110.0, 86.0, 5, 8, 'bottle'), // Low stock
      ('Floor Cleaner Pine (1L)', 'DEMO-047', 'Household', 155.0, 122.0, 4, 8, 'bottle'), // Low stock
      ('Garbage Bags Roll (30pcs)', 'DEMO-048', 'Household', 65.0, 48.0, 3, 6, 'pack'), // Low stock
      ('Whole Wheat Bread (400g)', 'DEMO-049', 'Bakery', 45.0, 36.0, 2, 10, 'pack'), // Low stock
      ('Butter Rusk Toast (300g)', 'DEMO-050', 'Bakery', 60.0, 46.0, 0, 8, 'pack'), // Out of stock
    ];

    final products = <Product>[];
    for (final spec in productSpecs) {
      products.add(
        await inv.addProduct(
          name: spec.$1,
          sku: spec.$2,
          category: spec.$3,
          sellingPrice: spec.$4,
          purchasePrice: spec.$5,
          currentStock: spec.$6,
          lowStockThreshold: spec.$7,
          unit: spec.$8,
        ),
      );
    }

    // Helper to fetch fresh product stock before billing
    Future<Product> freshProd(int index) async {
      return (await demoDb.inventory.getById(products[index].id)) ?? products[index];
    }

    // 3. Seed 28 Sales (mix of cash, credit, and partial)
    final salePlans = <(int, List<(int, int)>, String, double, String)>[
      (0, [(0, 1)], 'cash', 1850.0, 'Demo cash sale'),
      (1, [(0, 1), (1, 2)], 'partial', 646.0, 'Demo credit bill'),
      (2, [(2, 4), (4, 2)], 'credit', 0.0, 'Monthly grain supply'),
      (3, [(3, 2), (13, 1)], 'partial', 1500.0, 'Wholesale order'),
      (4, [(5, 3), (6, 5), (7, 4)], 'cash', 1368.0, 'Counter cash sale'),
      (5, [(16, 2), (17, 10), (18, 4)], 'credit', 0.0, 'Dairy morning crate'),
      (6, [(8, 4), (9, 5), (10, 3)], 'partial', 800.0, 'Pulses restock'),
      (7, [(11, 3), (12, 2), (21, 2)], 'credit', 0.0, 'Provision credit'),
      (8, [(0, 2), (28, 10), (14, 3)], 'partial', 2000.0, 'Catering bulk order'),
      (9, [(19, 4), (20, 6), (22, 2)], 'cash', 1022.0, 'Walk-in settlement'),
      (10, [(23, 3), (24, 4), (27, 10)], 'cash', 1022.0, 'Spice counter bill'),
      (11, [(3, 1), (4, 3), (29, 5)], 'credit', 0.0, 'Overdue khata bill'),
      (12, [(30, 4), (31, 3), (28, 8)], 'partial', 1000.0, 'Tea & coffee supply'),
      (13, [(32, 4), (33, 2), (34, 5)], 'credit', 0.0, 'Beverage crate'),
      (14, [(40, 6), (41, 2), (42, 3)], 'cash', 894.0, 'FMCG retail bill'),
      (15, [(28, 15), (16, 3), (1, 6)], 'credit', 0.0, 'Sweet shop order'),
      (16, [(4, 4), (18, 5), (27, 5)], 'partial', 1000.0, 'Bakery ingredients'),
      (17, [(0, 1), (2, 5), (22, 2)], 'cash', 3065.0, 'Hotel kitchen cash'),
      (18, [(35, 10), (36, 10), (39, 5)], 'credit', 0.0, 'Snacks shelf fill'),
      (19, [(44, 4), (37, 5), (38, 3)], 'cash', 1160.0, 'Retail cash bill'),
      (0, [(13, 2), (14, 4)], 'credit', 0.0, 'Follow-up oil order'),
      (3, [(25, 4), (26, 4), (27, 6)], 'cash', 1008.0, 'Spices cash bill'),
      (4, [(17, 12), (20, 5)], 'cash', 546.0, 'Morning dairy cash'),
      (6, [(0, 1), (3, 1)], 'credit', 0.0, 'Grain bags credit'),
      (8, [(1, 8), (2, 4)], 'cash', 1844.0, 'Event top-up cash'),
      (11, [(4, 2), (8, 3)], 'credit', 0.0, 'Additional credit'),
      (15, [(16, 2), (28, 10)], 'cash', 1200.0, 'Festival sweet order'),
      (18, [(30, 3), (35, 8)], 'cash', 920.0, 'Weekend counter sale'),
    ];

    for (final plan in salePlans) {
      final lineItems = <BillLineItem>[];
      var computedTotal = 0.0;
      for (final item in plan.$2) {
        final p = await freshProd(item.$1);
        lineItems.add(BillLineItem(product: p, quantity: item.$2));
        computedTotal += p.sellingPrice * item.$2;
      }
      await billing.createBill(
        customerId: customers[plan.$1].id,
        items: lineItems,
        paymentMode: plan.$3,
        enteredPaidAmount: plan.$3 == 'cash' ? computedTotal : plan.$4,
        notes: plan.$5,
      );
    }

    // 4. Seed 16 Customer Payments (partial & full settlements against credit customers)
    final paymentPlans = <(int, double, String, String)>[
      (1, 500.0, 'upi', 'Demo UPI settlement'),
      (1, 400.0, 'cash', 'Second installment'),
      (2, 600.0, 'upi', 'Partial khata payment'),
      (3, 1000.0, 'bank', 'NEFT transfer'),
      (5, 450.0, 'cash', 'Morning collection'),
      (6, 500.0, 'upi', 'GPay received'),
      (7, 400.0, 'cash', 'Counter payment'),
      (8, 1200.0, 'upi', 'Event advance settlement'),
      (11, 500.0, 'cash', 'Part payment'),
      (12, 400.0, 'upi', 'PhonePe settlement'),
      (13, 500.0, 'cash', 'Weekly collection'),
      (15, 1000.0, 'bank', 'Bank transfer'),
      (16, 600.0, 'cash', 'Bakery settlement'),
      (18, 350.0, 'upi', 'UPI payment'),
      (0, 1000.0, 'upi', 'Oil order advance'),
      (6, 700.0, 'cash', 'Grain khata payment'),
    ];

    for (final pPlan in paymentPlans) {
      final freshCustomer = await demoDb.customers.getById(customers[pPlan.$1].id);
      if (freshCustomer == null || freshCustomer.outstandingBalance <= 0) continue;
      final payAmount = pPlan.$2 > freshCustomer.outstandingBalance
          ? freshCustomer.outstandingBalance
          : pPlan.$2;
      if (payAmount <= 0) continue;
      await payment.recordPayment(
        customerId: freshCustomer.id,
        amount: payAmount,
        paymentMethod: pPlan.$3,
        notes: pPlan.$4,
      );
    }

    // 5. Seed 6 Stock Adjustments (total = 28 sales + 16 payments + 6 stock = 50 transactions)
    await inv.adjustStock(
      productId: products[0].id,
      deltaQty: 20,
      reason: 'Fresh mill arrival',
    );
    await inv.adjustStock(
      productId: products[1].id,
      deltaQty: 24,
      reason: 'Distributor restock',
    );
    await inv.adjustStock(
      productId: products[28].id,
      deltaQty: 30,
      reason: 'Sugar sack delivery',
    );
    await inv.adjustStock(
      productId: products[17].id,
      deltaQty: -4,
      reason: 'Spoilage / damaged packets',
    );
    await inv.adjustStock(
      productId: products[48].id,
      deltaQty: -1,
      reason: 'Expired stock write-off',
    );
    await inv.adjustStock(
      productId: products[30].id,
      deltaQty: 15,
      reason: 'Tea carton received',
    );

    // 6. Seed 5 Suppliers + 8 Supplier Purchases & Payments for Account -> Supplier Khata
    final s1 = await demoDb.suppliers.add(
      name: 'Karnataka Agro Mills',
      phone: '+91 98450 90001',
      address: 'APMC Yard, Hubballi',
      notes: 'Primary rice & pulses wholesaler',
    );
    final s2 = await demoDb.suppliers.add(
      name: 'Deccan Edible Oils Ltd',
      phone: '+91 98800 90002',
      address: 'Belgaum Road',
      notes: 'Bulk oil distributor',
    );
    final s3 = await demoDb.suppliers.add(
      name: 'Sahyadri Dairy Co-op',
      phone: '+91 94480 90003',
      address: 'Dharwad Dairy Circle',
      notes: 'Daily milk, ghee & paneer',
    );
    final s4 = await demoDb.suppliers.add(
      name: 'Malnad Spice Traders',
      phone: '+91 97410 90004',
      address: 'Sirsi Road',
      notes: 'Whole & ground spices',
    );
    await demoDb.suppliers.add(
      name: 'Metro FMCG Distributors',
      phone: '+91 99001 90005',
      address: 'Gokul Industrial Area',
      notes: 'Soaps, detergents & snacks',
    );

    await demoDb.suppliers.recordPurchase(
      supplierId: s1.id,
      amount: 42000.0,
      paymentMethod: 'credit',
      notes: 'Basmati & Toor Dal lot #104',
    );
    await demoDb.suppliers.recordPayment(
      supplierId: s1.id,
      amount: 25000.0,
      paymentMethod: 'bank',
      notes: 'RTGS settlement',
    );
    await demoDb.suppliers.recordPurchase(
      supplierId: s2.id,
      amount: 18500.0,
      paymentMethod: 'credit',
      notes: 'Sunflower & Groundnut oil cases',
    );
    await demoDb.suppliers.recordPayment(
      supplierId: s2.id,
      amount: 10000.0,
      paymentMethod: 'upi',
      notes: 'Partial UPI transfer',
    );
    await demoDb.suppliers.recordPurchase(
      supplierId: s3.id,
      amount: 9600.0,
      paymentMethod: 'credit',
      notes: 'Weekly dairy supply',
    );
    await demoDb.suppliers.recordPayment(
      supplierId: s3.id,
      amount: 9600.0,
      paymentMethod: 'cash',
      notes: 'Cleared weekly bill',
    );
    await demoDb.suppliers.recordPurchase(
      supplierId: s4.id,
      amount: 14200.0,
      paymentMethod: 'credit',
      notes: 'Turmeric, chilli & jeera sacks',
    );
    await demoDb.suppliers.recordPayment(
      supplierId: s4.id,
      amount: 6000.0,
      paymentMethod: 'upi',
      notes: 'Advance payment',
    );

    await demoDb.settings.save(
      MerchantSettings.defaults.copyWith(
        ownerName: 'Rajesh Sharma (Demo)',
        businessName: 'Sharma Kirana Demo Store',
        phone: '+91 98765 43210',
        upiId: 'sharmakirana@upi',
      ),
    );
  }
}
