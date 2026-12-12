import '../../domain/repositories/local_store.dart';
import 'local_store_sqlite.dart';

LocalStore createPlatformLocalStore() => SqliteLocalStore();

