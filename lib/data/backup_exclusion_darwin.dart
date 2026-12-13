import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

typedef _MallocNative = Pointer<Uint8> Function(Size size);
typedef _MallocDart = Pointer<Uint8> Function(int size);
typedef _FreeNative = Void Function(Pointer<Uint8> ptr);
typedef _FreeDart = void Function(Pointer<Uint8> ptr);

typedef _CfUrlCreateNative = Pointer<Void> Function(
  Pointer<Void> allocator,
  Pointer<Uint8> buffer,
  IntPtr bufLen,
  Uint8 isDirectory,
);
typedef _CfUrlCreateDart = Pointer<Void> Function(
  Pointer<Void> allocator,
  Pointer<Uint8> buffer,
  int bufLen,
  int isDirectory,
);

typedef _CfUrlSetResourcePropertyNative = Uint8 Function(
  Pointer<Void> url,
  Pointer<Void> key,
  Pointer<Void> propertyValue,
  Pointer<Pointer<Void>> error,
);
typedef _CfUrlSetResourcePropertyDart = int Function(
  Pointer<Void> url,
  Pointer<Void> key,
  Pointer<Void> propertyValue,
  Pointer<Pointer<Void>> error,
);

typedef _CfReleaseNative = Void Function(Pointer<Void> cf);
typedef _CfReleaseDart = void Function(Pointer<Void> cf);

final class _DarwinBackupBindings {
  _DarwinBackupBindings._()
    : _malloc = _libc.lookupFunction<_MallocNative, _MallocDart>('malloc'),
      _free = _libc.lookupFunction<_FreeNative, _FreeDart>('free'),
      _createUrl = _coreFoundation
          .lookupFunction<_CfUrlCreateNative, _CfUrlCreateDart>(
            'CFURLCreateFromFileSystemRepresentation',
          ),
      _setResourcePropertyForKey = _coreFoundation
          .lookupFunction<
            _CfUrlSetResourcePropertyNative,
            _CfUrlSetResourcePropertyDart
          >('CFURLSetResourcePropertyForKey'),
      _cfRelease = _coreFoundation
          .lookupFunction<_CfReleaseNative, _CfReleaseDart>('CFRelease'),
      _excludedFromBackupKey = _coreFoundation
          .lookup<Pointer<Void>>('kCFURLIsExcludedFromBackupKey')
          .value,
      _cfBooleanTrue = _coreFoundation
          .lookup<Pointer<Void>>('kCFBooleanTrue')
          .value;

  static final DynamicLibrary _libc = DynamicLibrary.process();
  static final DynamicLibrary _coreFoundation = DynamicLibrary.open(
    '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
  );

  static final _DarwinBackupBindings instance = _DarwinBackupBindings._();

  final _MallocDart _malloc;
  final _FreeDart _free;
  final _CfUrlCreateDart _createUrl;
  final _CfUrlSetResourcePropertyDart _setResourcePropertyForKey;
  final _CfReleaseDart _cfRelease;
  final Pointer<Void> _excludedFromBackupKey;
  final Pointer<Void> _cfBooleanTrue;

  /// Returns whether the excluded-from-backup property was actually set.
  bool exclude(String path, {required bool isDirectory}) {
    final pathBytes = utf8.encode(path);
    if (pathBytes.isEmpty) {
      return false;
    }

    Pointer<Uint8> pathBuffer = nullptr;
    Pointer<Uint8> errorOutPtr = nullptr;
    Pointer<Void> url = nullptr;

    try {
      pathBuffer = _malloc(pathBytes.length);
      errorOutPtr = _malloc(sizeOf<Pointer<Void>>());
      final errorOut = errorOutPtr.cast<Pointer<Void>>();
      errorOut.value = nullptr;

      pathBuffer.asTypedList(pathBytes.length).setAll(0, pathBytes);
      url = _createUrl(
        nullptr,
        pathBuffer,
        pathBytes.length,
        isDirectory ? 1 : 0,
      );
      if (url == nullptr) {
        return false;
      }

      final success = _setResourcePropertyForKey(
        url,
        _excludedFromBackupKey,
        _cfBooleanTrue,
        errorOut,
      );
      return success != 0 && errorOut.value == nullptr;
    } catch (_) {
      // Symbol lookup or FFI failure must never block database opening.
      return false;
    } finally {
      if (errorOutPtr != nullptr) {
        final errorOut = errorOutPtr.cast<Pointer<Void>>();
        if (errorOut.value != nullptr) {
          _cfRelease(errorOut.value);
        }
        _free(errorOutPtr);
      }
      if (url != nullptr) {
        _cfRelease(url);
      }
      if (pathBuffer != nullptr) {
        _free(pathBuffer);
      }
    }
  }
}

/// Applies `NSURLIsExcludedFromBackupKey` (`kCFURLIsExcludedFromBackupKey`)
/// on iOS and macOS so local time-tracking data is never backed up to iCloud
/// or Time Machine.
bool excludePathFromBackup(String path, {required bool isDirectory}) {
  if (!Platform.isIOS && !Platform.isMacOS) {
    return false;
  }
  try {
    return _DarwinBackupBindings.instance.exclude(
      path,
      isDirectory: isDirectory,
    );
  } catch (_) {
    // A failed FFI lookup must not prevent the database from opening;
    // the caller logs the failure instead.
    return false;
  }
}
