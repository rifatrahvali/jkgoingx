export 'database_connection_stub.dart'
    if (dart.library.js_interop) 'database_connection_web.dart'
    if (dart.library.ffi) 'database_connection_native.dart';
