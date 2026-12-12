import '../../domain/repositories/local_store.dart';
import 'local_store_factory_io.dart'
    if (dart.library.js_interop) 'local_store_factory_web.dart'
    if (dart.library.html) 'local_store_factory_web.dart';

LocalStore createLocalStore() => createPlatformLocalStore();

