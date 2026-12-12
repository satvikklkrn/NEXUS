import '../../domain/repositories/local_store.dart';
import 'local_store_indexeddb.dart';

LocalStore createPlatformLocalStore() => IndexedDbLocalStore();

