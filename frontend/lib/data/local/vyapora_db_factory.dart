import '../../domain/repositories/merchant_repositories.dart';
import 'vyapora_db_factory_io.dart'
    if (dart.library.js_interop) 'vyapora_db_factory_web.dart'
    if (dart.library.html) 'vyapora_db_factory_web.dart';

VyaporaDatabase createVyaporaDatabase({bool demoMode = false}) =>
    createPlatformVyaporaDatabase(demoMode: demoMode);
