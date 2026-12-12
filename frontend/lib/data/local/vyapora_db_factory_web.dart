import '../../domain/repositories/merchant_repositories.dart';
import 'vyapora_db_indexeddb.dart';

VyaporaDatabase createPlatformVyaporaDatabase({bool demoMode = false}) =>
    IndexedDbVyaporaDatabase(
      dbName: demoMode ? 'vyapora_demo_idb' : 'vyapora_phase3_idb',
      deviceId: demoMode ? 'demo-web-browser' : 'web-browser',
    );
