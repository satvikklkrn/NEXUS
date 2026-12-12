import '../../domain/repositories/merchant_repositories.dart';
import 'vyapora_db_indexeddb.dart';

VyaporaDatabase createPlatformVyaporaDatabase() => IndexedDbVyaporaDatabase();

