import '../../domain/repositories/merchant_repositories.dart';
import 'vyapora_db_sqlite.dart';

VyaporaDatabase createPlatformVyaporaDatabase({bool demoMode = false}) =>
    SqliteVyaporaDatabase(
      dbFileName: demoMode ? 'vyapora_demo.db' : 'vyapora_phase3.db',
      deviceId: demoMode ? 'demo-android-device' : 'android-device',
    );
