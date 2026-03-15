import 'dart:io';
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PhotoSwipeApp());
}

class _MonoPalette {
  static const Color background = Color(0xFF090909);
  static const Color backgroundSoft = Color(0xFF111111);
  static const Color surface = Color(0xFF151515);
  static const Color surfaceSoft = Color(0xFF1C1C1E);
  static const Color surfaceStrong = Color(0xFF242427);
  static const Color textPrimary = Color(0xFFF2F2F2);
  static const Color textMuted = Color(0xFFB8B8BC);
  static const Color border = Color(0x16FFFFFF);
  static const Color borderStrong = Color(0x24FFFFFF);
  static const Color shadow = Color(0x4A000000);
}

class PhotoSwipeApp extends StatelessWidget {
  const PhotoSwipeApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SwipeClean',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _MonoPalette.background,
        colorScheme: const ColorScheme.dark(
          primary: _MonoPalette.textPrimary,
          onPrimary: _MonoPalette.background,
          secondary: _MonoPalette.textMuted,
          onSecondary: _MonoPalette.background,
          surface: _MonoPalette.surface,
          onSurface: _MonoPalette.textPrimary,
          error: _MonoPalette.textMuted,
          onError: _MonoPalette.background,
        ),
        textTheme: const TextTheme(
          headlineLarge: TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -1.4,
          ),
          headlineMedium: TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -1.0,
          ),
          headlineSmall: TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
          ),
          titleLarge: TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
          titleMedium: TextStyle(fontWeight: FontWeight.w700),
          bodyLarge: TextStyle(height: 1.35),
          bodyMedium: TextStyle(height: 1.35),
        ),
        dividerColor: _MonoPalette.border,
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _MonoPalette.textPrimary,
            foregroundColor: _MonoPalette.background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: _MonoPalette.textPrimary,
            side: const BorderSide(color: _MonoPalette.borderStrong),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: _MonoPalette.textMuted,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: _MonoPalette.surfaceSoft.withValues(alpha: 0.96),
          contentTextStyle: const TextStyle(color: _MonoPalette.textPrimary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      home: home ?? const GallerySwipePage(),
    );
  }
}

enum SwipeDecision { keep, trash }

enum AppLanguage { english, spanish }

extension AppLanguageX on AppLanguage {
  String get code => this == AppLanguage.spanish ? 'es' : 'en';

  String get displayName => this == AppLanguage.spanish ? 'Espanol' : 'English';

  static AppLanguage fromCode(String? code) {
    return code == 'es' ? AppLanguage.spanish : AppLanguage.english;
  }
}

String _localized(AppLanguage language, String english, String spanish) {
  return language == AppLanguage.spanish ? spanish : english;
}

class GalleryStatsSnapshot {
  const GalleryStatsSnapshot({
    required this.totalSpaceFreedBytes,
    required this.totalPhotosReviewed,
  });

  final int totalSpaceFreedBytes;
  final int totalPhotosReviewed;
}

class GalleryStatsStore {
  const GalleryStatsStore(this.prefs);

  static const String _totalSpaceFreedKey = 'total_space_freed';
  static const String _totalPhotosReviewedKey = 'total_photos_reviewed';

  final SharedPreferences prefs;

  GalleryStatsSnapshot load() {
    return GalleryStatsSnapshot(
      totalSpaceFreedBytes: prefs.getInt(_totalSpaceFreedKey) ?? 0,
      totalPhotosReviewed: prefs.getInt(_totalPhotosReviewedKey) ?? 0,
    );
  }

  Future<void> save({
    required int totalSpaceFreedBytes,
    required int totalPhotosReviewed,
  }) async {
    await prefs.setInt(_totalSpaceFreedKey, totalSpaceFreedBytes);
    await prefs.setInt(_totalPhotosReviewedKey, totalPhotosReviewed);
  }
}

class GallerySwipePage extends StatefulWidget {
  const GallerySwipePage({super.key});

  @override
  State<GallerySwipePage> createState() => _GallerySwipePageState();
}

class _GallerySwipePageState extends State<GallerySwipePage>
    with SingleTickerProviderStateMixin {
  static const int _pageSize = 180;
  static const String _reviewedPhotoIdsKey = 'reviewed_photo_ids';
  static const String _appLanguageKey = 'app_language_code';
  static const String _giantHunterOptionId = '__giant_hunter__';
  static const int _giantHunterThresholdBytes = 20 * 1024 * 1024;

  final List<AssetPathEntity> _albums = <AssetPathEntity>[];
  final List<AssetEntity> _photos = <AssetEntity>[];
  final List<AssetEntity> photosToDelete = <AssetEntity>[];
  final Set<String> _trashIds = <String>{};
  final Set<String> _reviewedPhotoIds = <String>{};
  final Map<String, int> _assetSizeCache = <String, int>{};
  final Map<String, int> _trashBytesById = <String, int>{};
  final Set<String> _pendingTrashSizeIds = <String>{};

  late final AnimationController _swipeController;
  SharedPreferences? _prefs;
  GalleryStatsStore? _statsStore;
  AssetPathEntity? _selectedAlbum;

  Animation<Offset>? _swipeAnimation;
  VoidCallback? _onAnimationCompleted;
  Offset _dragOffset = Offset.zero;
  double _rotation = 0;

  bool _isLoading = true;
  bool _isDeleting = false;
  bool _isLimitedAccess = false;
  bool _isGiantHunterMode = false;
  String? _errorMessage;
  String? _permissionMessage;
  int _currentIndex = 0;
  int _totalSpaceFreedBytes = 0;
  int _totalPhotosReviewed = 0;
  AppLanguage _appLanguage = AppLanguage.english;

  bool get _isSupportedPlatform => Platform.isAndroid || Platform.isIOS;

  AssetEntity? get _currentPhoto =>
      _currentIndex < _photos.length ? _photos[_currentIndex] : null;

  AssetEntity? get _nextPhoto {
    final nextIndex = _currentIndex + 1;
    return nextIndex < _photos.length ? _photos[nextIndex] : null;
  }

  AssetEntity? get _latestDiscarded =>
      photosToDelete.isEmpty ? null : photosToDelete.last;

  int get _remainingPhotos =>
      (_photos.length - _currentIndex).clamp(0, _photos.length);

  int _trashBytesTotal = 0;

  bool get _isCalculatingTrashSize => _pendingTrashSizeIds.isNotEmpty;

  String get _selectedAlbumLabel {
    if (_isGiantHunterMode) {
      return _localized(_appLanguage, 'Large Files', 'Archivos grandes');
    }

    final album = _selectedAlbum;
    if (album == null) {
      return _localized(_appLanguage, 'Library', 'Biblioteca');
    }
    return album.isAll
        ? _localized(_appLanguage, 'All media', 'Todos los archivos')
        : album.name;
  }

  String? get _selectedSourceId =>
      _isGiantHunterMode ? _giantHunterOptionId : _selectedAlbum?.id;

  String get _trashSizeLabel {
    if (_isCalculatingTrashSize && _trashBytesTotal == 0) {
      return _localized(_appLanguage, 'Calculating...', 'Calculando...');
    }

    final formatted = _formatBytes(_trashBytesTotal);
    return _isCalculatingTrashSize && _trashBytesTotal > 0
        ? '$formatted+'
        : formatted;
  }

  @override
  void initState() {
    super.initState();
    _swipeController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 280),
          )
          ..addListener(_handleAnimationTick)
          ..addStatusListener(_handleAnimationStatus);

    if (_isSupportedPlatform) {
      _initializeApp();
    } else {
      _isLoading = false;
      _errorMessage = _localized(
        _appLanguage,
        'This MVP uses native gallery APIs and must run on Android or iOS.',
        'Este MVP usa APIs nativas de galeria y debe ejecutarse en Android o iOS.',
      );
    }
  }

  @override
  void dispose() {
    _swipeController.dispose();
    PhotoManager.stopChangeNotify();
    super.dispose();
  }

  void _handleAnimationTick() {
    final animation = _swipeAnimation;
    if (animation == null || !mounted) {
      return;
    }

    final width = MediaQuery.sizeOf(context).width;
    setState(() {
      _dragOffset = animation.value;
      _rotation = (_dragOffset.dx / width) * 0.08;
    });
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) {
      return;
    }

    final callback = _onAnimationCompleted;
    _onAnimationCompleted = null;
    _swipeAnimation = null;
    callback?.call();
  }

  Future<void> _initializeApp() async {
    await _loadReviewedPhotoIds();
    if (!mounted) {
      return;
    }
    await _bootstrap();
  }

  Future<void> _loadReviewedPhotoIds() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      _statsStore ??= GalleryStatsStore(_prefs!);
      _appLanguage = AppLanguageX.fromCode(_prefs!.getString(_appLanguageKey));
      final reviewedIds =
          _prefs!.getStringList(_reviewedPhotoIdsKey) ?? <String>[];
      _reviewedPhotoIds
        ..clear()
        ..addAll(reviewedIds);

      final stats = _statsStore!.load();
      _totalSpaceFreedBytes = stats.totalSpaceFreedBytes;
      _totalPhotosReviewed = stats.totalPhotosReviewed;
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        _localized(
          _appLanguage,
          'I could not restore the saved progress: $error',
          'No pude recuperar el progreso guardado: $error',
        ),
      );
    }
  }

  Future<void> _persistAppLanguage() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(_appLanguageKey, _appLanguage.code);
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        _localized(
          _appLanguage,
          'I could not save the selected language: $error',
          'No pude guardar el idioma seleccionado: $error',
        ),
      );
    }
  }

  Future<void> _persistReviewedPhotoIds() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      _statsStore ??= GalleryStatsStore(_prefs!);
      await _prefs!.setStringList(
        _reviewedPhotoIdsKey,
        _reviewedPhotoIds.toList(growable: false),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        _localized(
          _appLanguage,
          'I could not save the review progress: $error',
          'No pude guardar el progreso de revision: $error',
        ),
      );
    }
  }

  Future<void> _persistLifetimeStats() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      _statsStore ??= GalleryStatsStore(_prefs!);
      await _statsStore!.save(
        totalSpaceFreedBytes: _totalSpaceFreedBytes,
        totalPhotosReviewed: _totalPhotosReviewed,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        _localized(
          _appLanguage,
          'I could not save the stats: $error',
          'No pude guardar las estadisticas: $error',
        ),
      );
    }
  }

  Future<void> _recordReviewedSwipe() async {
    if (!mounted) {
      return;
    }

    setState(() {
      _totalPhotosReviewed += 1;
    });
    await _persistLifetimeStats();
  }

  Future<void> _recordFreedSpace(int bytes) async {
    if (bytes <= 0 || !mounted) {
      return;
    }

    setState(() {
      _totalSpaceFreedBytes += bytes;
    });
    await _persistLifetimeStats();
  }

  Future<void> _setAppLanguage(AppLanguage language) async {
    if (_appLanguage == language) {
      return;
    }

    setState(() {
      _appLanguage = language;
    });
    await _persistAppLanguage();
  }

  Future<void> _openLanguageSheet() async {
    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (context) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: _GlassPanel(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              borderRadius: BorderRadius.circular(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _localized(_appLanguage, 'Language', 'Idioma'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _localized(
                      _appLanguage,
                      'Choose how the app copy should be shown.',
                      'Elige en que idioma quieres ver la app.',
                    ),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  ...AppLanguage.values.map(
                    (language) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        language == AppLanguage.english
                            ? Icons.language_outlined
                            : Icons.translate_rounded,
                      ),
                      title: Text(language.displayName),
                      trailing: Icon(
                        _appLanguage == language
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: _appLanguage == language
                            ? _MonoPalette.textPrimary
                            : _MonoPalette.textMuted,
                      ),
                      onTap: () async {
                        await _setAppLanguage(language);
                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _bootstrap() async {
    if (!_isSupportedPlatform) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _permissionMessage = null;
    });

    try {
      final hasPermission = await _requestGalleryPermission();
      if (!mounted || !hasPermission) {
        return;
      }

      final permissionState = await PhotoManager.requestPermissionExtend();
      if (!mounted) {
        return;
      }

      if (!permissionState.hasAccess) {
        setState(() {
          _isLoading = false;
          _isLimitedAccess = false;
          _permissionMessage = _localized(
            _appLanguage,
            'I do not have access to your gallery. Grant permission to start reviewing photos and videos.',
            'No tengo acceso a la galeria. Concede permisos para empezar a revisar fotos o videos.',
          );
        });
        return;
      }

      _isLimitedAccess = permissionState.isLimited;
      await _loadAlbumsAndPhotos(preferredAlbumId: _selectedAlbum?.id);
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage = _localized(
          _appLanguage,
          'The gallery files could not be loaded. Details: $error',
          'No se pudieron leer los archivos de la galeria. Detalle: $error',
        );
      });
    }
  }

  Future<bool> _requestGalleryPermission() async {
    if (Platform.isIOS) {
      final status = await Permission.photos.request();
      return _handleGalleryPermissionResult(
        hasAccess: status.isGranted || status.isLimited,
        isPermanentlyDenied: status.isPermanentlyDenied,
      );
    } else if (Platform.isAndroid) {
      final androidVersion =
          int.tryParse(await PhotoManager.systemVersion()) ?? 33;
      if (androidVersion >= 33) {
        final statuses = await <Permission>[
          Permission.photos,
          Permission.videos,
        ].request();
        final photoStatus =
            statuses[Permission.photos] ?? PermissionStatus.denied;
        final videoStatus =
            statuses[Permission.videos] ?? PermissionStatus.denied;
        final hasPhotoAccess = photoStatus.isGranted || photoStatus.isLimited;
        final hasVideoAccess = videoStatus.isGranted || videoStatus.isLimited;

        if (hasPhotoAccess && !hasVideoAccess && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _showSnackBar(
              _localized(
                _appLanguage,
                'I have access to photos, but not videos. Grant both permissions if you want to review clips.',
                'He recibido acceso a fotos, pero no a videos. Concede ambos permisos si quieres revisar clips.',
              ),
            );
          });
        }

        return _handleGalleryPermissionResult(
          hasAccess: hasPhotoAccess || hasVideoAccess,
          isPermanentlyDenied:
              photoStatus.isPermanentlyDenied &&
              videoStatus.isPermanentlyDenied,
        );
      }

      final status = await Permission.storage.request();
      return _handleGalleryPermissionResult(
        hasAccess: status.isGranted || status.isLimited,
        isPermanentlyDenied: status.isPermanentlyDenied,
      );
    } else {
      return false;
    }
  }

  bool _handleGalleryPermissionResult({
    required bool hasAccess,
    required bool isPermanentlyDenied,
  }) {
    if (hasAccess) {
      return true;
    }

    if (!mounted) {
      return false;
    }

    setState(() {
      _isLoading = false;
      _permissionMessage = isPermanentlyDenied
          ? _localized(
              _appLanguage,
              'Permission is blocked. Open system settings to enable access to photos and videos.',
              'El permiso quedo bloqueado. Abre los ajustes del sistema para habilitar el acceso a fotos y videos.',
            )
          : _localized(
              _appLanguage,
              'Without photo or storage permission I cannot load the gallery.',
              'Sin permiso de fotos o almacenamiento no puedo cargar la galeria.',
            );
    });
    return false;
  }

  FilterOptionGroup _buildMediaFilter() {
    const mediaFilterOption = FilterOption(
      sizeConstraint: SizeConstraint(ignoreSize: true),
    );
    return FilterOptionGroup(
      imageOption: mediaFilterOption,
      videoOption: mediaFilterOption,
      orders: <OrderOption>[
        const OrderOption(type: OrderOptionType.createDate, asc: false),
      ],
    );
  }

  AssetPathEntity _resolveAllAlbum(List<AssetPathEntity> albums) {
    for (final album in albums) {
      if (album.isAll) {
        return album;
      }
    }
    return albums.first;
  }

  Future<void> _loadAlbumsAndPhotos({String? preferredAlbumId}) async {
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      filterOption: _buildMediaFilter(),
    );

    if (!mounted) {
      return;
    }

    final selectableAlbums =
        albums.where((album) => album.albumType == 1).toList(growable: false)
          ..sort((a, b) {
            if (a.isAll && !b.isAll) {
              return -1;
            }
            if (!a.isAll && b.isAll) {
              return 1;
            }
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });

    if (selectableAlbums.isEmpty) {
      setState(() {
        _albums.clear();
        _selectedAlbum = null;
        _photos.clear();
        _currentIndex = 0;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    final allAlbum = _resolveAllAlbum(selectableAlbums);
    final selectedAlbum = _resolveSelectedAlbum(
      selectableAlbums,
      preferredAlbumId ?? _selectedAlbum?.id,
    );
    final filteredAssets = _isGiantHunterMode
        ? await _loadGiantHunterAssets(allAlbum)
        : await _loadUnreviewedAssetsFromAlbum(selectedAlbum);

    if (!mounted) {
      return;
    }

    setState(() {
      _albums
        ..clear()
        ..addAll(selectableAlbums);
      _selectedAlbum = _isGiantHunterMode ? allAlbum : selectedAlbum;
      _photos
        ..clear()
        ..addAll(filteredAssets);
      _currentIndex = 0;
      _isLoading = false;
      _errorMessage = null;
    });
  }

  AssetPathEntity _resolveSelectedAlbum(
    List<AssetPathEntity> albums,
    String? preferredAlbumId,
  ) {
    if (preferredAlbumId != null) {
      for (final album in albums) {
        if (album.id == preferredAlbumId) {
          return album;
        }
      }
    }

    for (final album in albums) {
      if (album.isAll) {
        return album;
      }
    }

    return albums.first;
  }

  Future<List<AssetEntity>> _loadUnreviewedAssetsFromAlbum(
    AssetPathEntity album,
  ) async {
    final filteredAssets = <AssetEntity>[];
    var page = 0;

    while (filteredAssets.length < _pageSize) {
      final batch = await album.getAssetListPaged(page: page, size: _pageSize);
      if (batch.isEmpty) {
        break;
      }

      filteredAssets.addAll(
        batch.where((asset) => !_reviewedPhotoIds.contains(asset.id)),
      );

      if (batch.length < _pageSize) {
        break;
      }

      page += 1;
    }

    filteredAssets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
    return filteredAssets;
  }

  Future<List<AssetEntity>> _loadGiantHunterAssets(
    AssetPathEntity album,
  ) async {
    final rankedAssets = <({AssetEntity asset, int bytes})>[];
    var page = 0;

    while (true) {
      final batch = await album.getAssetListPaged(page: page, size: _pageSize);
      if (batch.isEmpty) {
        break;
      }

      final candidates = batch
          .where((asset) => !_reviewedPhotoIds.contains(asset.id))
          .toList(growable: false);

      final sizedBatch = await Future.wait(
        candidates.map(
          (asset) async =>
              (asset: asset, bytes: await _resolveAssetSize(asset)),
        ),
      );

      rankedAssets.addAll(
        sizedBatch.where((item) => item.bytes >= _giantHunterThresholdBytes),
      );

      if (batch.length < _pageSize) {
        break;
      }

      page += 1;
    }

    rankedAssets.sort((a, b) => b.bytes.compareTo(a.bytes));
    return rankedAssets
        .take(_pageSize)
        .map((item) => item.asset)
        .toList(growable: false);
  }

  Future<void> _onAlbumSelected(String? albumId) async {
    if (albumId == null || albumId == _selectedSourceId) {
      return;
    }

    final selectedAlbum = _albums.firstWhere(
      (album) => album.id == albumId,
      orElse: () => _selectedAlbum ?? _albums.first,
    );
    final allAlbum = _resolveAllAlbum(_albums);

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isGiantHunterMode = albumId == _giantHunterOptionId;
    });

    try {
      final filteredAssets = _isGiantHunterMode
          ? await _loadGiantHunterAssets(allAlbum)
          : await _loadUnreviewedAssetsFromAlbum(selectedAlbum);
      if (!mounted) {
        return;
      }

      setState(() {
        _selectedAlbum = _isGiantHunterMode ? allAlbum : selectedAlbum;
        _photos
          ..clear()
          ..addAll(filteredAssets);
        _currentIndex = 0;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage = _isGiantHunterMode
            ? _localized(
                _appLanguage,
                'The Giant Hunter files could not be loaded. Details: $error',
                'No se pudieron leer los archivos del modo Caza-Gigantes. Detalle: $error',
              )
            : _localized(
                _appLanguage,
                'The files from album ${selectedAlbum.name} could not be loaded. Details: $error',
                'No se pudieron leer los archivos del album ${selectedAlbum.name}. Detalle: $error',
              );
      });
    }
  }

  Future<void> _resetReviewedProgress() async {
    _reviewedPhotoIds.clear();
    photosToDelete.clear();
    _trashIds.clear();
    _assetSizeCache.clear();
    _pendingTrashSizeIds.clear();
    _trashBytesById.clear();
    _trashBytesTotal = 0;

    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.remove(_reviewedPhotoIdsKey);
    } catch (error) {
      if (mounted) {
        _showSnackBar(
          _localized(
            _appLanguage,
            'I could not clear the saved progress: $error',
            'No pude limpiar el progreso guardado: $error',
          ),
        );
      }
      return;
    }

    if (!mounted) {
      return;
    }

    _showSnackBar(
      _localized(_appLanguage, 'Progress reset.', 'Progreso reiniciado.'),
    );
    await _bootstrap();
  }

  Future<void> _confirmResetReviewedProgress() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF0D1015),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
          ),
          title: Text(
            _localized(_appLanguage, 'Reset progress', 'Reiniciar progreso'),
          ),
          content: Text(
            _localized(
              _appLanguage,
              'This will show all previously reviewed photos and videos again. Useful while developing.',
              'Esto volvera a mostrar todas las fotos y videos ya revisados. Es util para pruebas de desarrollo.',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_localized(_appLanguage, 'Cancel', 'Cancelar')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_localized(_appLanguage, 'Reset', 'Reiniciar')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    await _resetReviewedProgress();
  }

  void _trackTrashAssetSize(AssetEntity asset) {
    final cachedBytes = _assetSizeCache[asset.id];
    if (cachedBytes != null) {
      _applyTrashBytes(asset.id, cachedBytes);
      return;
    }

    if (!_pendingTrashSizeIds.add(asset.id)) {
      return;
    }

    _resolveTrashAssetSize(asset);
  }

  Future<int> _resolveAssetSize(AssetEntity asset) async {
    final cachedBytes = _assetSizeCache[asset.id];
    if (cachedBytes != null) {
      return cachedBytes;
    }

    try {
      final file = await asset.originFile ?? await asset.file;
      final resolvedBytes = file == null ? 0 : await file.length();
      _assetSizeCache[asset.id] = resolvedBytes;
      return resolvedBytes;
    } catch (_) {
      _assetSizeCache[asset.id] = 0;
      return 0;
    }
  }

  Future<void> _resolveTrashAssetSize(AssetEntity asset) async {
    final resolvedBytes = await _resolveAssetSize(asset);
    _pendingTrashSizeIds.remove(asset.id);

    if (!mounted) {
      return;
    }

    _applyTrashBytes(asset.id, resolvedBytes);
  }

  void _applyTrashBytes(String assetId, int bytes) {
    if (!_trashIds.contains(assetId) || _trashBytesById.containsKey(assetId)) {
      return;
    }

    setState(() {
      _trashBytesById[assetId] = bytes;
      _trashBytesTotal += bytes;
    });
  }

  void _removeTrashBytes(String assetId) {
    final removedBytes = _trashBytesById.remove(assetId);
    if (removedBytes == null) {
      return;
    }

    _trashBytesTotal -= removedBytes;
    if (_trashBytesTotal < 0) {
      _trashBytesTotal = 0;
    }
  }

  Future<void> _openSettings() async {
    await openAppSettings();
  }

  Future<void> _presentLimitedPicker() async {
    try {
      await PhotoManager.presentLimited(type: RequestType.common);
      await _bootstrap();
    } catch (error) {
      _showSnackBar(
        _localized(
          _appLanguage,
          'The limited access picker could not be opened: $error',
          'No se pudo abrir el selector limitado: $error',
        ),
      );
    }
  }

  Future<void> _openTrashSheet() async {
    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.74,
              minChildSize: 0.42,
              maxChildSize: 0.94,
              expand: false,
              builder: (context, scrollController) {
                return TrashBottomSheet(
                  controller: scrollController,
                  photos: photosToDelete,
                  language: _appLanguage,
                  isDeleting: _isDeleting,
                  trashSizeLabel: _trashSizeLabel,
                  isCalculatingSize: _isCalculatingTrashSize,
                  onPreview: _openMediaViewer,
                  onRestore: (asset) {
                    _restorePhotoFromTrash(asset);
                    setSheetState(() {});
                  },
                  onDeleteAll: photosToDelete.isEmpty
                      ? null
                      : () async {
                          await _confirmDeleteMarkedPhotos();
                          if (mounted) {
                            setSheetState(() {});
                          }
                        },
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _openMediaViewer(AssetEntity asset) async {
    if (!mounted) {
      return;
    }

    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (_, _, _) =>
            MediaViewerPage(asset: asset, language: _appLanguage),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: child,
          );
        },
      ),
    );
  }

  Future<void> _openStatsPage() async {
    if (!mounted) {
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatsPage(
          totalPhotosReviewed: _totalPhotosReviewed,
          totalSpaceFreedBytes: _totalSpaceFreedBytes,
          language: _appLanguage,
        ),
      ),
    );
  }

  void _restorePhotoFromTrash(AssetEntity asset) {
    if (!_trashIds.contains(asset.id)) {
      return;
    }

    setState(() {
      _trashIds.remove(asset.id);
      photosToDelete.removeWhere((item) => item.id == asset.id);
      _pendingTrashSizeIds.remove(asset.id);
      _removeTrashBytes(asset.id);
    });

    _showSnackBar(
      _localized(
        _appLanguage,
        'File removed from the trash.',
        'Archivo quitado de la papelera.',
      ),
    );
  }

  Future<void> _confirmDeleteMarkedPhotos() async {
    if (photosToDelete.isEmpty) {
      _showSnackBar(
        _localized(
          _appLanguage,
          'The trash is empty.',
          'La papelera esta vacia.',
        ),
      );
      return;
    }

    final count = photosToDelete.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF0D1015),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
          ),
          title: Text(
            _localized(_appLanguage, 'Empty trash', 'Vaciar papelera'),
          ),
          content: Text(
            _localized(
              _appLanguage,
              '$count files will be deleted from the device in one go. On Android, the system may move them to trash or ask for extra confirmation.',
              'Se intentaran borrar $count archivos del dispositivo de una sola vez. En Android el sistema puede moverlos a la papelera o pedir confirmacion adicional.',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_localized(_appLanguage, 'Cancel', 'Cancelar')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: _MonoPalette.textPrimary,
                foregroundColor: _MonoPalette.background,
              ),
              child: Text(_localized(_appLanguage, 'Delete', 'Borrar')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    await _deleteMarkedPhotos();
  }

  Future<void> _deleteMarkedPhotos() async {
    setState(() {
      _isDeleting = true;
    });

    try {
      final itemsToDelete = List<AssetEntity>.from(photosToDelete);
      final bytesById = <String, int>{};
      for (final asset in itemsToDelete) {
        bytesById[asset.id] =
            _trashBytesById[asset.id] ?? await _resolveAssetSize(asset);
      }

      final ids = itemsToDelete
          .map((asset) => asset.id)
          .toList(growable: false);
      final deletedIds = await PhotoManager.editor.deleteWithIds(ids);

      if (!mounted) {
        return;
      }

      if (deletedIds.isEmpty) {
        _showSnackBar(
          _localized(
            _appLanguage,
            'No marked files could be deleted.',
            'No se pudo borrar ningun archivo marcado.',
          ),
        );
        return;
      }

      final deletedSet = deletedIds.toSet();
      final historicalFreedBytes = deletedIds.fold<int>(
        0,
        (sum, id) => sum + (bytesById[id] ?? 0),
      );
      final removedBeforeCurrent = _photos
          .take(_currentIndex)
          .where((asset) => deletedSet.contains(asset.id))
          .length;

      setState(() {
        photosToDelete.removeWhere((asset) => deletedSet.contains(asset.id));
        _trashIds.removeAll(deletedSet);
        _photos.removeWhere((asset) => deletedSet.contains(asset.id));
        for (final deletedId in deletedSet) {
          _pendingTrashSizeIds.remove(deletedId);
          _removeTrashBytes(deletedId);
        }
        _currentIndex = (_currentIndex - removedBeforeCurrent).clamp(
          0,
          _photos.length,
        );
      });

      await _recordFreedSpace(historicalFreedBytes);
      _showSnackBar(
        _localized(
          _appLanguage,
          '${deletedIds.length} files deleted or moved to trash.',
          '${deletedIds.length} archivos eliminados o enviados a la papelera.',
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        _localized(
          _appLanguage,
          'Error while deleting marked files: $error',
          'Error al borrar los archivos marcados: $error',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _handlePanUpdate(DragUpdateDetails details, double width) {
    if (_swipeController.isAnimating || _currentPhoto == null) {
      return;
    }

    setState(() {
      _dragOffset += details.delta;
      _rotation = (_dragOffset.dx / width) * 0.08;
    });
  }

  void _handlePanEnd(double width, double height, double velocityX) {
    if (_swipeController.isAnimating || _currentPhoto == null) {
      return;
    }

    final shouldSwipe =
        _dragOffset.dx.abs() > width * 0.22 || velocityX.abs() > 850;

    if (shouldSwipe) {
      final decision = (_dragOffset.dx + (velocityX * 0.08)) >= 0
          ? SwipeDecision.keep
          : SwipeDecision.trash;
      _animateSwipeOut(decision, width, height);
      return;
    }

    _animateBackToCenter();
  }

  void _animateBackToCenter() {
    _swipeController.duration = const Duration(milliseconds: 260);
    _swipeAnimation = Tween<Offset>(begin: _dragOffset, end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _swipeController, curve: Curves.easeOutBack),
        );
    _onAnimationCompleted = () {
      if (!mounted) {
        return;
      }
      setState(() {
        _dragOffset = Offset.zero;
        _rotation = 0;
      });
    };
    _swipeController
      ..reset()
      ..forward();
  }

  void _animateSwipeOut(SwipeDecision decision, double width, double height) {
    _swipeController.duration = const Duration(milliseconds: 230);

    final xTarget = decision == SwipeDecision.keep
        ? width * 1.35
        : -width * 1.35;
    final yTarget = _dragOffset.dy.sign * height * 0.12;

    _swipeAnimation =
        Tween<Offset>(
          begin: _dragOffset,
          end: Offset(xTarget, yTarget),
        ).animate(
          CurvedAnimation(parent: _swipeController, curve: Curves.easeInCubic),
        );

    _onAnimationCompleted = () => _commitSwipe(decision);
    _swipeController
      ..reset()
      ..forward();
  }

  void _triggerButtonSwipe(SwipeDecision decision) {
    if (_currentPhoto == null || _swipeController.isAnimating) {
      return;
    }

    final size = MediaQuery.sizeOf(context);
    _animateSwipeOut(decision, size.width, size.height);
  }

  void _commitSwipe(SwipeDecision decision) {
    final current = _currentPhoto;
    if (current == null || !mounted) {
      return;
    }

    final shouldPersistReviewedId = _reviewedPhotoIds.add(current.id);
    var addedToTrash = false;

    setState(() {
      if (decision == SwipeDecision.trash && _trashIds.add(current.id)) {
        photosToDelete.add(current);
        addedToTrash = true;
      }

      _currentIndex += 1;
      _dragOffset = Offset.zero;
      _rotation = 0;
    });

    if (shouldPersistReviewedId) {
      _persistReviewedPhotoIds();
    }

    _recordReviewedSwipe();

    if (addedToTrash) {
      _trackTrashAssetSize(current);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        toolbarHeight: 62,
        title: _GlassPanel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          borderRadius: BorderRadius.circular(18),
          child: Text(
            'SWIPECLEAN',
            style: theme.textTheme.labelLarge?.copyWith(
              color: _MonoPalette.textMuted,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.4,
            ),
          ),
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: HeaderIconButton(
              icon: Icons.translate_rounded,
              tooltip: _localized(_appLanguage, 'Language', 'Idioma'),
              onPressed: _openLanguageSheet,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: HeaderIconButton(
              icon: Icons.insights_outlined,
              tooltip: _localized(_appLanguage, 'Stats', 'Estadisticas'),
              onPressed: _openStatsPage,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: HeaderIconButton(
              icon: Icons.restart_alt_rounded,
              tooltip: _localized(
                _appLanguage,
                'Reset progress',
                'Reiniciar progreso',
              ),
              onPressed: _confirmResetReviewedProgress,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: TrashBadgeButton(
              count: photosToDelete.length,
              isBusy: _isDeleting,
              sizeLabel: _trashSizeLabel,
              isCalculatingSize: _isCalculatingTrashSize,
              onPressed: _openTrashSheet,
            ),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: _AmbientBackground()),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    _MonoPalette.backgroundSoft,
                    _MonoPalette.background,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 72, 18, 14),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: _buildBody(theme),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (!_isSupportedPlatform) {
      return _StatusPane(
        key: ValueKey<String>('unsupported'),
        icon: Icons.phone_android_outlined,
        title: _localized(_appLanguage, 'Mobile only', 'Solo movil'),
        subtitle: _localized(
          _appLanguage,
          'Run this app on Android or iOS to access the device gallery.',
          'Ejecuta esta app en Android o iOS para acceder a la galeria del dispositivo.',
        ),
      );
    }

    if (_permissionMessage != null) {
      return _StatusPane(
        key: const ValueKey<String>('permission'),
        icon: Icons.lock_outline_rounded,
        title: _localized(
          _appLanguage,
          'Permission required',
          'Permiso requerido',
        ),
        subtitle: _permissionMessage!,
        actionLabel: _localized(_appLanguage, 'Try again', 'Reintentar'),
        onAction: _bootstrap,
        secondaryLabel: _localized(
          _appLanguage,
          'Open settings',
          'Abrir ajustes',
        ),
        onSecondaryAction: _openSettings,
      );
    }

    if (_isLoading && _albums.isEmpty) {
      return _StatusPane(
        key: ValueKey<String>('loading'),
        icon: Icons.photo_library_outlined,
        title: _localized(
          _appLanguage,
          'Reading your gallery',
          'Leyendo tu galeria',
        ),
        subtitle: _localized(
          _appLanguage,
          'Requesting permissions and loading your recent photos and videos...',
          'Solicitando permisos y cargando tus fotos y videos recientes...',
        ),
        isLoading: true,
      );
    }

    if (_errorMessage != null && _albums.isEmpty) {
      return _StatusPane(
        key: const ValueKey<String>('error'),
        icon: Icons.error_outline_rounded,
        title: _localized(_appLanguage, 'Something went wrong', 'Algo fallo'),
        subtitle: _errorMessage!,
        actionLabel: _localized(_appLanguage, 'Try again', 'Reintentar'),
        onAction: _bootstrap,
      );
    }

    if (_albums.isEmpty) {
      return _StatusPane(
        key: const ValueKey<String>('no-albums'),
        icon: Icons.photo_album_outlined,
        title: _localized(
          _appLanguage,
          'No albums found',
          'No he encontrado albumes',
        ),
        subtitle: _localized(
          _appLanguage,
          'When the system exposes photos or videos here, you will be able to filter them by folder.',
          'Cuando el sistema exponga fotos o videos aqui, podras filtrarlos por carpetas.',
        ),
        actionLabel: _localized(
          _appLanguage,
          'Reload gallery',
          'Recargar galeria',
        ),
        onAction: _bootstrap,
      );
    }

    return Column(
      key: const ValueKey<String>('gallery'),
      children: <Widget>[
        _buildAlbumSelector(theme),
        const SizedBox(height: 10),
        _buildHeroHeader(theme),
        const SizedBox(height: 12),
        Expanded(child: _buildGalleryStage(theme)),
        if (!_isLoading && _currentPhoto != null) ...<Widget>[
          const SizedBox(height: 12),
          _buildActionDock(theme),
        ],
      ],
    );
  }

  Widget _buildAlbumSelector(ThemeData theme) {
    return _GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      borderRadius: BorderRadius.circular(22),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.photo_album_outlined,
            size: 20,
            color: _MonoPalette.textMuted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedSourceId,
                isExpanded: true,
                borderRadius: BorderRadius.circular(20),
                dropdownColor: _MonoPalette.surfaceStrong,
                icon: const Icon(
                  Icons.expand_more_rounded,
                  color: _MonoPalette.textMuted,
                ),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: _MonoPalette.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
                items: <DropdownMenuItem<String>>[
                  ..._albums.map(
                    (album) => DropdownMenuItem<String>(
                      value: album.id,
                      child: Text(
                        album.isAll
                            ? _localized(
                                _appLanguage,
                                'All media',
                                'Todos los archivos',
                              )
                            : album.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DropdownMenuItem<String>(
                    value: _giantHunterOptionId,
                    child: Text(
                      _localized(
                        _appLanguage,
                        'Large Files (Giant Hunter)',
                        'Archivos grandes (Caza-Gigantes)',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: _isLoading ? null : _onAlbumSelected,
              ),
            ),
          ),
          const SizedBox(width: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _isLoading
                ? const SizedBox(
                    key: ValueKey<String>('album-loading'),
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    '$_remainingPhotos',
                    key: const ValueKey<String>('album-count'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: _MonoPalette.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGalleryStage(ThemeData theme) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return _StatusPane(
        key: const ValueKey<String>('album-error'),
        icon: Icons.error_outline_rounded,
        title: _localized(
          _appLanguage,
          'Could not open this album',
          'No pude abrir este album',
        ),
        subtitle: _errorMessage!,
        actionLabel: _localized(_appLanguage, 'Reload album', 'Recargar album'),
        onAction: _selectedSourceId == null
            ? _bootstrap
            : () => _onAlbumSelected(_selectedSourceId),
      );
    }

    if (_currentPhoto == null) {
      return _StatusPane(
        key: const ValueKey<String>('empty'),
        icon: Icons.auto_awesome_rounded,
        title: _localized(
          _appLanguage,
          'Nothing else left to review',
          'No queda mas contenido por revisar',
        ),
        subtitle: photosToDelete.isEmpty
            ? _localized(
                _appLanguage,
                'There are no more pending files in $_selectedAlbumLabel. Change album or reload the gallery.',
                'Ya no quedan archivos pendientes en $_selectedAlbumLabel. Cambia de album o recarga la galeria.',
              )
            : _localized(
                _appLanguage,
                'You are done with $_selectedAlbumLabel. You still have ${photosToDelete.length} files waiting in the trash.',
                'En $_selectedAlbumLabel ya terminaste. Tienes ${photosToDelete.length} archivos esperando en la papelera.',
              ),
        actionLabel: _localized(_appLanguage, 'Reload album', 'Recargar album'),
        onAction: _selectedSourceId == null
            ? _bootstrap
            : () => _onAlbumSelected(_selectedSourceId),
        secondaryLabel: _isLimitedAccess
            ? _localized(
                _appLanguage,
                'Select more files',
                'Seleccionar mas archivos',
              )
            : _localized(_appLanguage, 'Open trash', 'Abrir papelera'),
        onSecondaryAction: _isLimitedAccess
            ? _presentLimitedPicker
            : _openTrashSheet,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final dragProgress = (_dragOffset.dx.abs() / (width * 0.32)).clamp(
          0.0,
          1.0,
        );
        final decision = _dragOffset.dx > 24
            ? SwipeDecision.keep
            : _dragOffset.dx < -24
            ? SwipeDecision.trash
            : null;

        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (_nextPhoto != null)
              Transform.translate(
                offset: Offset(0, lerpDouble(28, 10, dragProgress)!),
                child: Transform.scale(
                  scale: lerpDouble(0.94, 0.985, dragProgress)!,
                  child: Opacity(
                    opacity: lerpDouble(0.54, 0.88, dragProgress)!,
                    child: IgnorePointer(
                      child: PhotoDeckCard(
                        asset: _nextPhoto!,
                        language: _appLanguage,
                      ),
                    ),
                  ),
                ),
              ),
            GestureDetector(
              onTap: () => _openMediaViewer(_currentPhoto!),
              onPanUpdate: (details) => _handlePanUpdate(details, width),
              onPanEnd: (details) => _handlePanEnd(
                width,
                height,
                details.velocity.pixelsPerSecond.dx,
              ),
              child: Transform.translate(
                offset: _dragOffset,
                child: Transform.rotate(
                  angle: _rotation,
                  child: PhotoDeckCard(
                    asset: _currentPhoto!,
                    swipeDecision: decision,
                    language: _appLanguage,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeroHeader(ThemeData theme) {
    final latestDiscarded = _latestDiscarded;
    final subtitle = latestDiscarded == null
        ? _isGiantHunterMode
              ? _localized(
                  _appLanguage,
                  'Giant Hunter mode - only files larger than ${_formatBytes(_giantHunterThresholdBytes)}',
                  'Modo Caza-Gigantes - solo archivos de mas de ${_formatBytes(_giantHunterThresholdBytes)}',
                )
              : _localized(
                  _appLanguage,
                  'Current album: $_selectedAlbumLabel',
                  'Album actual: $_selectedAlbumLabel',
                )
        : _localized(
            _appLanguage,
            '$_selectedAlbumLabel - Last discarded: ${_buildAssetTitle(latestDiscarded)}',
            '$_selectedAlbumLabel - Ultimo descarte: ${_buildAssetTitle(latestDiscarded)}',
          );

    return _GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderRadius: BorderRadius.circular(24),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _localized(
                    _appLanguage,
                    '$_remainingPhotos items left to review',
                    '$_remainingPhotos archivos por revisar',
                  ),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _MetricPill(
            label: _localized(_appLanguage, 'Trash', 'Papelera'),
            value: '${photosToDelete.length}',
            subtitle: _trashSizeLabel,
            valueColor: _MonoPalette.textPrimary,
          ),
        ],
      ),
    );
  }

  Widget _buildActionDock(ThemeData theme) {
    return _GlassPanel(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      borderRadius: BorderRadius.circular(24),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: SwipeActionButton(
                  icon: Icons.close_rounded,
                  color: const Color(0xFF7D7D82),
                  title: _localized(_appLanguage, 'Discard', 'Descartar'),
                  subtitle: _localized(
                    _appLanguage,
                    'Move to trash',
                    'Mandar a papelera',
                  ),
                  onPressed: () => _triggerButtonSwipe(SwipeDecision.trash),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SwipeActionButton(
                  icon: Icons.favorite_rounded,
                  color: _MonoPalette.textPrimary,
                  title: _localized(_appLanguage, 'Keep', 'Conservar'),
                  subtitle: _localized(
                    _appLanguage,
                    'Continue to the next one',
                    'Seguir con la siguiente',
                  ),
                  onPressed: () => _triggerButtonSwipe(SwipeDecision.keep),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _localized(
              _appLanguage,
              'Left discards. Right keeps.',
              'Izquierda borra. Derecha conserva.',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60),
          ),
        ],
      ),
    );
  }

  String _buildAssetTitle(AssetEntity asset) {
    return _assetTitle(asset, _appLanguage);
  }
}

class PhotoDeckCard extends StatefulWidget {
  const PhotoDeckCard({
    super.key,
    required this.asset,
    this.swipeDecision,
    this.language = AppLanguage.english,
  });

  final AssetEntity asset;
  final SwipeDecision? swipeDecision;
  final AppLanguage language;

  @override
  State<PhotoDeckCard> createState() => _PhotoDeckCardState();
}

class _PhotoDeckCardState extends State<PhotoDeckCard> {
  static const _thumbnailOption = ThumbnailOption(
    size: ThumbnailSize(1600, 2200),
    quality: 92,
  );

  late Future<Uint8List?> _previewFuture;

  @override
  void initState() {
    super.initState();
    _previewFuture = _loadPreview();
  }

  @override
  void didUpdateWidget(covariant PhotoDeckCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _previewFuture = _loadPreview();
    }
  }

  Future<Uint8List?> _loadPreview() {
    return widget.asset.thumbnailDataWithOption(_thumbnailOption);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final swipeDecision = widget.swipeDecision;
    final isVideo = widget.asset.type == AssetType.video;
    final swipeColor = switch (swipeDecision) {
      SwipeDecision.keep => _MonoPalette.textPrimary,
      SwipeDecision.trash => _MonoPalette.textMuted,
      null => null,
    };
    final swipeText = switch (swipeDecision) {
      SwipeDecision.keep => _localized(widget.language, 'KEEP', 'SEGUIR'),
      SwipeDecision.trash => _localized(widget.language, 'TRASH', 'PAPELERA'),
      null => '',
    };
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(34),
        border: Border.all(color: _MonoPalette.borderStrong),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: _MonoPalette.shadow,
            blurRadius: 28,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    _MonoPalette.surfaceStrong,
                    _MonoPalette.surface,
                  ],
                ),
              ),
            ),
            FutureBuilder<Uint8List?>(
              future: _previewFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError || snapshot.data == null) {
                  return _CardFallback(language: widget.language);
                }

                return _DeckAssetPreview(
                  bytes: snapshot.data!,
                  padding: const EdgeInsets.all(18),
                );
              },
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0x22000000),
                    Color(0x00000000),
                    Color(0x66000000),
                  ],
                  stops: <double>[0.0, 0.46, 1.0],
                ),
              ),
            ),
            if (isVideo)
              Positioned(
                left: 18,
                bottom: 18,
                child: _VideoBadge(
                  durationLabel: _formatVideoDuration(
                    widget.asset.videoDuration,
                  ),
                ),
              ),
            if (swipeDecision != null && swipeColor != null)
              Positioned(
                top: 22,
                right: 22,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.26),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: swipeColor.withValues(alpha: 0.9),
                      width: 1.4,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Text(
                    swipeText,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: swipeColor,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: SizedBox(
                  height: 110,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x00000000),
                          Color(0x33000000),
                          Color(0x77000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoBadge extends StatelessWidget {
  const _VideoBadge({required this.durationLabel});

  final String durationLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _MonoPalette.borderStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            durationLabel,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckAssetPreview extends StatelessWidget {
  const _DeckAssetPreview({
    required this.bytes,
    this.padding = const EdgeInsets.all(16),
  });

  final Uint8List bytes;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Transform.scale(
              scale: 1.08,
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Colors.black.withValues(alpha: 0.18),
                  Colors.black.withValues(alpha: 0.08),
                  Colors.black.withValues(alpha: 0.24),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: padding,
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
          ),
        ),
      ],
    );
  }
}

class MediaViewerPage extends StatefulWidget {
  const MediaViewerPage({
    super.key,
    required this.asset,
    this.language = AppLanguage.english,
  });

  final AssetEntity asset;
  final AppLanguage language;

  @override
  State<MediaViewerPage> createState() => _MediaViewerPageState();
}

class _MediaViewerPageState extends State<MediaViewerPage> {
  VideoPlayerController? _videoController;
  Future<void>? _videoInitialization;
  File? _mediaFile;
  Object? _loadError;
  bool _isPreparing = true;
  bool _isPlaybackBusy = false;
  Duration? _pendingSeekPosition;

  bool get _isVideo => widget.asset.type == AssetType.video;
  AppLanguage get _language => widget.language;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      if (_isVideo) {
        final (controller, file) = await _prepareVideoController();
        if (!mounted) {
          await controller?.dispose();
          return;
        }

        if (controller == null) {
          setState(() {
            _isPreparing = false;
            _loadError = _localized(
              _language,
              'This video could not be opened.',
              'No se pudo abrir este video.',
            );
          });
          return;
        }

        setState(() {
          _mediaFile = file;
          _videoController = controller;
          _isPreparing = false;
        });
        return;
      }

      final file = await widget.asset.file;
      if (!mounted) {
        return;
      }

      if (file == null) {
        setState(() {
          _isPreparing = false;
          _loadError = _localized(
            _language,
            'The file could not be opened.',
            'No se pudo abrir el archivo.',
          );
        });
        return;
      }

      setState(() {
        _mediaFile = file;
        _isPreparing = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isPreparing = false;
        _loadError = error;
      });
    }
  }

  Future<(VideoPlayerController?, File?)> _prepareVideoController() async {
    final localFile = await widget.asset.originFile ?? await widget.asset.file;
    if (localFile != null) {
      final localController = VideoPlayerController.file(
        localFile,
        viewType: VideoViewType.platformView,
      );
      try {
        final initialization = localController.initialize();
        await initialization;
        await localController.setLooping(true);
        await localController.setVolume(1.0);
        localController.addListener(_handleVideoControllerChange);
        _videoInitialization = initialization;
        return (localController, localFile);
      } catch (_) {
        localController.removeListener(_handleVideoControllerChange);
        await localController.dispose();
      }
    }

    final mediaUrl = await widget.asset.getMediaUrl();
    if (mediaUrl == null || mediaUrl.isEmpty) {
      return (null, null);
    }

    final uri = Uri.parse(mediaUrl);
    final remoteController =
        defaultTargetPlatform == TargetPlatform.android &&
            uri.scheme == 'content'
        ? VideoPlayerController.contentUri(
            uri,
            viewType: VideoViewType.platformView,
          )
        : VideoPlayerController.networkUrl(
            uri,
            viewType: VideoViewType.platformView,
          );
    try {
      final initialization = remoteController.initialize();
      await initialization;
      await remoteController.setLooping(true);
      await remoteController.setVolume(1.0);
      remoteController.addListener(_handleVideoControllerChange);
      _videoInitialization = initialization;
      return (remoteController, null);
    } catch (_) {
      remoteController.removeListener(_handleVideoControllerChange);
      await remoteController.dispose();
      return (null, null);
    }
  }

  @override
  void dispose() {
    _videoController?.removeListener(_handleVideoControllerChange);
    _videoController?.dispose();
    super.dispose();
  }

  void _handleVideoControllerChange() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  Future<void> _togglePlayback() async {
    final controller = _videoController;
    if (controller == null || _isPlaybackBusy) {
      return;
    }

    setState(() {
      _isPlaybackBusy = true;
      _loadError = null;
    });

    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadError = _localized(
          _language,
          'This video could not be played. $error',
          'No se pudo reproducir este video. $error',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isPlaybackBusy = false;
        });
      }
    }
  }

  Future<void> _seekRelative(Duration offset) async {
    final controller = _videoController;
    if (controller == null) {
      return;
    }

    final target = _clampDuration(
      controller.value.position + offset,
      controller.value.duration,
    );
    await controller.seekTo(target);
  }

  Future<void> _seekTo(Duration target) async {
    final controller = _videoController;
    if (controller == null) {
      return;
    }

    await controller.seekTo(_clampDuration(target, controller.value.duration));
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    final controller = _videoController;
    if (controller == null) {
      return;
    }

    await controller.setPlaybackSpeed(speed);
    if (mounted) {
      setState(() {});
    }
  }

  Duration _clampDuration(Duration target, Duration max) {
    if (target < Duration.zero) {
      return Duration.zero;
    }
    if (max <= Duration.zero) {
      return Duration.zero;
    }
    if (target > max) {
      return max;
    }
    return target;
  }

  double _sliderValueFor(VideoPlayerController controller) {
    final position = _pendingSeekPosition ?? controller.value.position;
    final max = _sliderMaxFor(controller);
    return position.inMilliseconds.toDouble().clamp(0, max);
  }

  double _sliderMaxFor(VideoPlayerController controller) {
    final durationMs = controller.value.duration.inMilliseconds.toDouble();
    return durationMs <= 0 ? 1 : durationMs;
  }

  String _speedLabel(double speed) {
    if ((speed - speed.roundToDouble()).abs() < 0.01) {
      return '${speed.toInt()}x';
    }
    return '${speed.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}x';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFF050608),
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.black.withValues(alpha: 0.96),
                      const Color(0xFF050608),
                    ],
                  ),
                ),
              ),
            ),
            Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      IconButton.filledTonal(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _assetTitle(widget.asset, _language),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                _MediaInfoChip(
                                  label: _mediaLabel(widget.asset, _language),
                                ),
                                _MediaInfoChip(
                                  label: _orientationLabel(
                                    widget.asset,
                                    _language,
                                  ),
                                ),
                                _MediaInfoChip(
                                  label:
                                      '${widget.asset.width}x${widget.asset.height}',
                                ),
                                if (_isVideo)
                                  _MediaInfoChip(
                                    label: _formatVideoDuration(
                                      widget.asset.videoDuration,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                      child: _buildViewerBody(theme),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: _GlassPanel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _isVideo
                                ? _localized(
                                    _language,
                                    'Use the timeline, jump 10 seconds, and change the speed to review the clip more comfortably.',
                                    'Usa la linea temporal, salta 10 segundos y cambia la velocidad para revisar el clip con calma.',
                                  )
                                : _localized(
                                    _language,
                                    'Zoom and pan to inspect the image and its real orientation more closely.',
                                    'Haz zoom o desplaza para revisar mejor la imagen y su orientacion real.',
                                  ),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewerBody(ThemeData theme) {
    if (_isPreparing) {
      return const CircularProgressIndicator();
    }

    if (_loadError != null) {
      return _GlassPanel(
        padding: const EdgeInsets.all(24),
        borderRadius: BorderRadius.circular(28),
        child: Text(
          _localized(
            _language,
            'This content could not be opened.\n$_loadError',
            'No se pudo abrir este contenido.\n$_loadError',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
      );
    }

    if (_isVideo) {
      final controller = _videoController;
      if (controller == null) {
        return const SizedBox.shrink();
      }

      return FutureBuilder<void>(
        future: _videoInitialization,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const CircularProgressIndicator();
          }

          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Center(
                  child: _ViewerFrame(
                    child: AspectRatio(
                      aspectRatio: controller.value.aspectRatio == 0
                          ? 9 / 16
                          : controller.value.aspectRatio,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            VideoPlayer(controller),
                            if (controller.value.isBuffering)
                              const Center(
                                child: SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                            Positioned.fill(
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: _togglePlayback,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 180),
                                    opacity: controller.value.isPlaying ? 0 : 1,
                                    child: Center(
                                      child: Container(
                                        width: 84,
                                        height: 84,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.black.withValues(
                                            alpha: 0.5,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 46,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _GlassPanel(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  children: <Widget>[
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 16,
                        ),
                        inactiveTrackColor: Colors.white12,
                        activeTrackColor: _MonoPalette.textPrimary,
                        thumbColor: _MonoPalette.textPrimary,
                        overlayColor: _MonoPalette.textPrimary.withValues(
                          alpha: 0.12,
                        ),
                      ),
                      child: Slider(
                        value: _sliderValueFor(controller),
                        max: _sliderMaxFor(controller),
                        onChanged: (value) {
                          setState(() {
                            _pendingSeekPosition = Duration(
                              milliseconds: value.round(),
                            );
                          });
                        },
                        onChangeEnd: (value) async {
                          final target = Duration(milliseconds: value.round());
                          setState(() {
                            _pendingSeekPosition = null;
                          });
                          await _seekTo(target);
                        },
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        Text(
                          _formatVideoDuration(
                            _pendingSeekPosition ?? controller.value.position,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white70,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _formatVideoDuration(controller.value.duration),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white54,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        IconButton.filledTonal(
                          onPressed: () =>
                              _seekRelative(const Duration(seconds: -10)),
                          icon: const Icon(Icons.replay_10_rounded),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filled(
                          onPressed: _togglePlayback,
                          style: IconButton.styleFrom(
                            backgroundColor: _MonoPalette.textPrimary,
                            foregroundColor: _MonoPalette.background,
                          ),
                          iconSize: 30,
                          icon: Icon(
                            _isPlaybackBusy
                                ? Icons.hourglass_top_rounded
                                : controller.value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filledTonal(
                          onPressed: () =>
                              _seekRelative(const Duration(seconds: 10)),
                          icon: const Icon(Icons.forward_10_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: <double>[0.75, 1.0, 1.5, 2.0]
                          .map(
                            (speed) => ChoiceChip(
                              label: Text(_speedLabel(speed)),
                              selected:
                                  (controller.value.playbackSpeed - speed)
                                      .abs() <
                                  0.01,
                              onSelected: (_) => _setPlaybackSpeed(speed),
                              selectedColor: Colors.white.withValues(
                                alpha: 0.12,
                              ),
                              labelStyle: TextStyle(
                                color:
                                    (controller.value.playbackSpeed - speed)
                                            .abs() <
                                        0.01
                                    ? _MonoPalette.textPrimary
                                    : Colors.white70,
                                fontWeight: FontWeight.w700,
                              ),
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.04,
                              ),
                            ),
                          )
                          .toList(growable: false),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
    }

    if (_mediaFile == null) {
      return const SizedBox.shrink();
    }

    return InteractiveViewer(
      minScale: 0.8,
      maxScale: 4.0,
      child: Center(
        child: _ViewerFrame(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Image.file(_mediaFile!, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

class StatsPage extends StatelessWidget {
  const StatsPage({
    super.key,
    required this.totalPhotosReviewed,
    required this.totalSpaceFreedBytes,
    this.language = AppLanguage.english,
  });

  final int totalPhotosReviewed;
  final int totalSpaceFreedBytes;
  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _localized(language, 'Stats', 'Estadisticas'),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: _AmbientBackground()),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    _MonoPalette.backgroundSoft,
                    _MonoPalette.background,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 84, 18, 24),
              children: <Widget>[
                _GlassPanel(
                  padding: const EdgeInsets.all(22),
                  borderRadius: BorderRadius.circular(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _localized(
                          language,
                          'Your lifetime progress',
                          'Tu progreso historico',
                        ),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _localized(
                          language,
                          'These numbers are stored persistently and include everything you have reviewed or permanently deleted.',
                          'Estas cifras se guardan de forma persistente y cuentan todo lo que has revisado o eliminado definitivamente.',
                        ),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _StatsPanel(
                  icon: Icons.swipe_rounded,
                  label: _localized(
                    language,
                    'Total photos reviewed',
                    'Fotos revisadas en total',
                  ),
                  value: '$totalPhotosReviewed',
                  caption: _localized(
                    language,
                    'Every swipe adds one point to your history.',
                    'Cada swipe suma un punto a tu historial.',
                  ),
                ),
                const SizedBox(height: 14),
                _StatsPanel(
                  icon: Icons.delete_sweep_outlined,
                  label: _localized(
                    language,
                    'Historical space freed',
                    'Espacio historico liberado',
                  ),
                  value: _formatBytes(totalSpaceFreedBytes),
                  caption: _localized(
                    language,
                    'This only increases when you confirm permanent deletion from the trash.',
                    'Solo cuenta cuando confirmas el borrado definitivo desde la papelera.',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  const _StatsPanel({
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
  });

  final IconData icon;
  final String label;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return _GlassPanel(
      padding: const EdgeInsets.all(22),
      borderRadius: BorderRadius.circular(28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.06),
              border: Border.all(color: _MonoPalette.borderStrong),
            ),
            child: Icon(icon, color: _MonoPalette.textPrimary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  value,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  caption,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SwipeActionButton extends StatelessWidget {
  const SwipeActionButton({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                color.withValues(alpha: 0.12),
                color.withValues(alpha: 0.04),
              ],
            ),
            border: Border.all(color: _MonoPalette.borderStrong),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border.all(color: _MonoPalette.borderStrong),
                ),
                child: Icon(icon, color: color, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaInfoChip extends StatelessWidget {
  const _MediaInfoChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _MonoPalette.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ViewerFrame extends StatelessWidget {
  const _ViewerFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: _MonoPalette.borderStrong),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: _MonoPalette.shadow,
            blurRadius: 24,
            offset: Offset(0, 14),
          ),
        ],
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Colors.white.withValues(alpha: 0.05),
            Colors.white.withValues(alpha: 0.02),
          ],
        ),
      ),
      padding: const EdgeInsets.all(8),
      child: child,
    );
  }
}

class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: _GlassPanel(
        padding: EdgeInsets.zero,
        borderRadius: BorderRadius.circular(20),
        blurSigma: 12,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onPressed,
            child: SizedBox(width: 54, height: 54, child: Icon(icon, size: 22)),
          ),
        ),
      ),
    );
  }
}

class TrashBadgeButton extends StatelessWidget {
  const TrashBadgeButton({
    super.key,
    required this.count,
    required this.isBusy,
    required this.onPressed,
    this.sizeLabel,
    this.isCalculatingSize = false,
  });

  final int count;
  final bool isBusy;
  final VoidCallback onPressed;
  final String? sizeLabel;
  final bool isCalculatingSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSize = sizeLabel != null && sizeLabel!.isNotEmpty;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: <Widget>[
        _GlassPanel(
          padding: EdgeInsets.zero,
          borderRadius: BorderRadius.circular(24),
          blurSigma: 18,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: isBusy ? null : onPressed,
              child: SizedBox(
                height: 58,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      isBusy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                              ),
                            )
                          : const Icon(Icons.delete_outline_rounded),
                      if (showSize) ...<Widget>[
                        const SizedBox(width: 10),
                        Text(
                          sizeLabel!,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: _MonoPalette.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (isCalculatingSize && !isBusy) ...<Widget>[
                          const SizedBox(width: 8),
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: -2,
          right: -2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: count == 0
                  ? _MonoPalette.surfaceStrong
                  : _MonoPalette.textPrimary,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _MonoPalette.borderStrong),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                color: count == 0
                    ? _MonoPalette.textPrimary
                    : _MonoPalette.background,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class TrashBottomSheet extends StatelessWidget {
  const TrashBottomSheet({
    super.key,
    required this.photos,
    required this.onRestore,
    required this.onPreview,
    this.language = AppLanguage.english,
    this.onDeleteAll,
    this.isDeleting = false,
    this.trashSizeLabel = '0 B',
    this.isCalculatingSize = false,
    this.controller,
  });

  final List<AssetEntity> photos;
  final ValueChanged<AssetEntity> onRestore;
  final ValueChanged<AssetEntity> onPreview;
  final AppLanguage language;
  final Future<void> Function()? onDeleteAll;
  final bool isDeleting;
  final String trashSizeLabel;
  final bool isCalculatingSize;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trashedPhotos = photos.reversed.toList(growable: false);
    final deleteLabel = _localized(
      language,
      'Delete permanently and free $trashSizeLabel',
      'Borrar definitivamente y liberar $trashSizeLabel',
    );

    return SafeArea(
      top: false,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(34)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(34),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  const Color(0xFF10141A).withValues(alpha: 0.98),
                  const Color(0xFF090B10).withValues(alpha: 0.98),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: <Widget>[
                const SizedBox(height: 12),
                Container(
                  width: 48,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _localized(
                          language,
                          'Current trash',
                          'Papelera parcial',
                        ),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        trashedPhotos.isEmpty
                            ? _localized(
                                language,
                                'You have not marked any files for deletion yet.',
                                'Todavia no has marcado archivos para borrar.',
                              )
                            : _localized(
                                language,
                                '${trashedPhotos.length} files ready to review or restore. Estimated space: $trashSizeLabel${isCalculatingSize ? ' updating' : ''}.',
                                '${trashedPhotos.length} archivos listos para revisar o restaurar. Espacio estimado: $trashSizeLabel${isCalculatingSize ? ' en actualizacion' : ''}.',
                              ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                      if (trashedPhotos.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: isDeleting || onDeleteAll == null
                                ? null
                                : () async {
                                    await onDeleteAll!.call();
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: _MonoPalette.textPrimary,
                              foregroundColor: _MonoPalette.background,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 15,
                              ),
                            ),
                            icon: isDeleting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.delete_sweep_outlined),
                            label: Text(
                              deleteLabel,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
                Expanded(
                  child: trashedPhotos.isEmpty
                      ? _TrashEmptyState(language: language)
                      : ListView.separated(
                          controller: controller,
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                          itemCount: trashedPhotos.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final asset = trashedPhotos[index];
                            return _TrashPhotoTile(
                              asset: asset,
                              language: language,
                              onPreview: () => onPreview(asset),
                              onRestore: () => onRestore(asset),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrashPhotoTile extends StatelessWidget {
  const _TrashPhotoTile({
    required this.asset,
    required this.language,
    required this.onPreview,
    required this.onRestore,
  });

  final AssetEntity asset;
  final AppLanguage language;
  final VoidCallback onPreview;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _MonoPalette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GestureDetector(
            onTap: onPreview,
            child: _TrashThumbnail(asset: asset),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _MonoPalette.border),
                  ),
                  child: Text(
                    _localized(
                      language,
                      'Marked for deletion',
                      'Marcada para borrar',
                    ),
                    style: TextStyle(
                      color: _MonoPalette.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _assetTitle(asset, language),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _mediaSummary(asset, language),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white60,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _prettyDate(asset.createDateTime, language),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: onPreview,
                      icon: const Icon(Icons.open_in_full_rounded, size: 18),
                      label: Text(_localized(language, 'View', 'Ver')),
                    ),
                    OutlinedButton.icon(
                      onPressed: onRestore,
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: Text(_localized(language, 'Restore', 'Restaurar')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _MonoPalette.textPrimary,
                        side: const BorderSide(
                          color: _MonoPalette.borderStrong,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrashThumbnail extends StatelessWidget {
  const _TrashThumbnail({required this.asset});

  static const ThumbnailOption _thumbnailOption = ThumbnailOption(
    size: ThumbnailSize(480, 640),
    quality: 80,
  );

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 78,
        height: 96,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(
              color: const Color(0xFF1A2028),
              child: FutureBuilder<Uint8List?>(
                future: asset.thumbnailDataWithOption(_thumbnailOption),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }

                  if (snapshot.hasError || snapshot.data == null) {
                    return Icon(
                      asset.type == AssetType.video
                          ? Icons.videocam_outlined
                          : Icons.photo_outlined,
                      color: Colors.white54,
                    );
                  }

                  return Image.memory(
                    snapshot.data!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  );
                },
              ),
            ),
            if (asset.type == AssetType.video) ...<Widget>[
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Colors.black.withValues(alpha: 0.04),
                        Colors.black.withValues(alpha: 0.14),
                        Colors.black.withValues(alpha: 0.44),
                      ],
                    ),
                  ),
                ),
              ),
              const Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 28,
                  color: Colors.white,
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.52),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _formatVideoDuration(asset.videoDuration),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.label,
    required this.value,
    required this.valueColor,
    this.subtitle,
  });

  final String label;
  final String value;
  final Color valueColor;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _MonoPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: valueColor,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white60,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GlassPanel extends StatelessWidget {
  const _GlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blurSigma = 14,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.025),
              ],
            ),
            border: Border.all(color: _MonoPalette.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _StatusPane extends StatelessWidget {
  const _StatusPane({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.isLoading = false,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondaryAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool isLoading;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: _GlassPanel(
          padding: const EdgeInsets.all(28),
          borderRadius: BorderRadius.circular(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      Colors.white.withValues(alpha: 0.16),
                      Colors.white.withValues(alpha: 0.06),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: isLoading
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : Icon(icon, size: 40, color: Colors.white70),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: Colors.white70,
                ),
              ),
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: onAction,
                    child: Text(actionLabel!),
                  ),
                ),
              ],
              if (secondaryLabel != null &&
                  onSecondaryAction != null) ...<Widget>[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: onSecondaryAction,
                    child: Text(secondaryLabel!),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TrashEmptyState extends StatelessWidget {
  const _TrashEmptyState({this.language = AppLanguage.english});

  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
              child: const Icon(
                Icons.auto_delete_outlined,
                size: 40,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _localized(language, 'Trash is empty', 'Papelera vacia'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _localized(
                language,
                'Items you discard will appear here so you can restore them before deleting anything.',
                'Los archivos que descartes iran apareciendo aqui para poder restaurarlos antes de borrar nada.',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          top: -80,
          left: -20,
          child: _GlowOrb(
            size: 200,
            colors: const <Color>[Color(0x14FFFFFF), Color(0x00FFFFFF)],
          ),
        ),
        Positioned(
          top: 160,
          right: -60,
          child: _GlowOrb(
            size: 180,
            colors: const <Color>[Color(0x0FFFFFFF), Color(0x00FFFFFF)],
          ),
        ),
        Positioned(
          bottom: -90,
          left: 20,
          child: _GlowOrb(
            size: 220,
            colors: const <Color>[Color(0x0BFFFFFF), Color(0x00FFFFFF)],
          ),
        ),
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.colors});

  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: colors),
        ),
      ),
    );
  }
}

class _CardFallback extends StatelessWidget {
  const _CardFallback({this.language = AppLanguage.english});

  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[_MonoPalette.surfaceStrong, _MonoPalette.surface],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.broken_image_outlined,
              size: 54,
              color: Colors.white70,
            ),
            const SizedBox(height: 10),
            Text(
              _localized(
                language,
                'This file could not be previewed',
                'No se pudo previsualizar este archivo',
              ),
              style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

String _assetTitle(
  AssetEntity asset, [
  AppLanguage language = AppLanguage.english,
]) {
  final title = asset.title?.trim();
  if (title == null || title.isEmpty) {
    return asset.type == AssetType.video
        ? _localized(language, 'Untitled video', 'Video sin nombre')
        : _localized(language, 'Untitled photo', 'Foto sin nombre');
  }
  return title;
}

String _mediaLabel(
  AssetEntity asset, [
  AppLanguage language = AppLanguage.english,
]) {
  return asset.type == AssetType.video
      ? _localized(language, 'Video', 'Video')
      : _localized(language, 'Photo', 'Foto');
}

String _orientationLabel(
  AssetEntity asset, [
  AppLanguage language = AppLanguage.english,
]) {
  if (asset.width == 0 || asset.height == 0) {
    return _localized(language, 'Unknown size', 'Tamano desconocido');
  }
  if (asset.width == asset.height) {
    return _localized(language, 'Square', 'Cuadrado');
  }
  return asset.width > asset.height
      ? _localized(language, 'Horizontal', 'Horizontal')
      : _localized(language, 'Vertical', 'Vertical');
}

String _mediaSummary(
  AssetEntity asset, [
  AppLanguage language = AppLanguage.english,
]) {
  final parts = <String>[
    _mediaLabel(asset, language),
    _orientationLabel(asset, language),
  ];

  if (asset.type == AssetType.video) {
    parts.add(_formatVideoDuration(asset.videoDuration));
  } else if (asset.width > 0 && asset.height > 0) {
    parts.add('${asset.width}x${asset.height}');
  }

  return parts.join(' / ');
}

String _formatVideoDuration(Duration? duration) {
  final value = duration ?? Duration.zero;
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60);
  final seconds = value.inSeconds.remainder(60);

  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

String _formatBytes(int bytes) {
  if (bytes <= 0) {
    return '0 B';
  }

  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;

  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex += 1;
  }

  final decimals = unitIndex == 0
      ? 0
      : value >= 100
      ? 0
      : 1;
  final text = value
      .toStringAsFixed(decimals)
      .replaceFirst(RegExp(r'\.0$'), '');
  return '$text ${units[unitIndex]}';
}

String _prettyDate(
  DateTime date, [
  AppLanguage language = AppLanguage.english,
]) {
  final months = language == AppLanguage.spanish
      ? const <String>[
          'Ene',
          'Feb',
          'Mar',
          'Abr',
          'May',
          'Jun',
          'Jul',
          'Ago',
          'Sep',
          'Oct',
          'Nov',
          'Dic',
        ]
      : const <String>[
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ];

  final month = months[(date.month - 1).clamp(0, 11)];
  final day = date.day.toString().padLeft(2, '0');
  return '$day $month ${date.year}';
}
