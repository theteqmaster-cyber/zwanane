class AppConstants {
  // P2P Network Configuration
  static const int discoveryPort = 41820;
  static const int p2pServerPort = 41821;
  static const Duration discoveryInterval = Duration(seconds: 3);
  static const Duration peerTimeout = Duration(seconds: 35);
  static const Duration tcpHealthCheckInterval = Duration(seconds: 10);
  static const String multicastAddress = '239.255.255.250';
  static const String defaultClusterId = 'mpas_zwanane_cluster_22';
  
  // App Version & Decentralized Update Check
  // v1.1.4+18 is the FINAL release in the 1.1.4 series — next up is the 1.1.5 series.
  static const String appVersion = '1.1.4';
  static const int appBuildNumber = 18;
  static const bool isTestingBuild =
      bool.fromEnvironment('ZWANANE_TESTING', defaultValue: false);
  static const String displayVersion = isTestingBuild
      ? 'v$appVersion+$appBuildNumber (testing)'
      : 'v$appVersion+$appBuildNumber';
  static const int catchupThresholdDays = 5;
  
  // Storage
  static const String dbName = 'zwanane.db';
  static const String blobsDirName = 'blobs';
  static const String updatesDirName = 'updates';
  static const String mflixDirName = 'mflix';
  static const String prefCachedPeerIps = 'pref_cached_peer_ips';
  
  // Shared Preferences Keys
  static const String prefDeviceId = 'pref_device_id';
  static const String prefDeviceName = 'pref_device_name';
  static const String prefClusterKey = 'pref_cluster_key';
  static const String prefAutoSyncBlobs = 'pref_auto_sync_blobs';
  static const String prefCurrencySymbol = 'pref_currency_symbol';
  static const String prefDefaultCurrency = '\$';
  static const String prefPrintExchangeRate = 'pref_print_exchange_rate'; // ZAR to USD rate
  static const String prefThemeMode = 'pref_theme_mode'; // 'dark' | 'light'
  
  // Supported Document Extensions for Ulwazi
  static const List<String> documentExtensions = [
    'pdf', 'epub', 'txt', 'md', 'doc', 'docx', 'ppt', 'pptx', 'xls', 'xlsx'
  ];
  static const List<String> imageExtensions = [
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'svg'
  ];
  static const List<String> mediaExtensions = [
    'mp4', 'mkv', 'avi', 'mov', 'webm', 'mp3', 'wav', 'm4a', 'aac'
  ];

  // Federal Reserve Financial Domain Categories
  static const List<String> inflowCategories = [
    'Salary & Wages',
    'Freelance / Gig',
    'Business Revenue',
    'Debt Repayment Received',
    'Gift / Allowance',
    'Dividends / Yield',
    'Asset Sale',
    'Other Inflow',
  ];

  static const List<String> groceryCategories = [
    'Fresh Produce',
    'Dairy & Eggs',
    'Meat & Poultry',
    'Pantry & Staples',
    'Bakery & Grains',
    'Frozen Foods',
    'Beverages',
    'Snacks & Treats',
    'Household & Cleaning',
    'Toiletries & Personal',
    'Other Groceries',
  ];

  static const List<String> wardrobeCategories = [
    'T-Shirts & Tops',
    'Pants & Jeans',
    'Suits & Formalwear',
    'Hoodies & Sweaters',
    'Jackets & Outerwear',
    'Shoes & Sneakers',
    'Activewear / Gym',
    'Underwear & Socks',
    'Accessories & Belts',
    'Watches & Jewelry',
    'Other Clothing',
  ];

  static const List<String> wishlistPriorities = [
    'Essential Need',
    'Productivity / Career',
    'Desire / Want',
    'Luxury Goal',
  ];

  static const List<String> investmentAssetClasses = [
    'Equities & Stocks',
    'Crypto & Digital Assets',
    'Real Estate & Land',
    'Agriculture & Livestock',
    'Money Market & T-Bills',
    'Business Equity',
    'Precious Metals',
    'Foreign Exchange / Forex',
    'Other Investment',
  ];

  static const List<String> debtPriorities = [
    'Urgent / Overdue',
    'High Priority',
    'Medium Priority',
    'Low Priority',
  ];
}
