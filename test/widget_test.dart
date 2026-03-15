import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';

import 'package:photo_swipe/main.dart';

void main() {
  testWidgets('trash badge shows current count', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TrashBadgeButton(count: 3, isBusy: false, onPressed: () {}),
          ),
        ),
      ),
    );

    expect(find.text('3'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });

  testWidgets('trash bottom sheet renders empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrashBottomSheet(
            photos: <AssetEntity>[],
            onRestore: _noopRestore,
            onPreview: _noopPreview,
          ),
        ),
      ),
    );

    expect(find.text('Trash is empty'), findsOneWidget);
    expect(
      find.textContaining('Items you discard will appear here'),
      findsOneWidget,
    );
  });

  testWidgets('trash bottom sheet renders spanish copy when selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TrashBottomSheet(
            photos: <AssetEntity>[],
            language: AppLanguage.spanish,
            onRestore: _noopRestore,
            onPreview: _noopPreview,
          ),
        ),
      ),
    );

    expect(find.text('Papelera vacia'), findsOneWidget);
    expect(
      find.textContaining('Los archivos que descartes iran apareciendo aqui'),
      findsOneWidget,
    );
  });

  testWidgets('trash preview action is exposed', (tester) async {
    var previewed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrashBottomSheet(
            photos: <AssetEntity>[
              _buildAsset(
                id: 'video-1',
                title: 'clip.mp4',
                createDateSecond: 1710200000,
                typeInt: 2,
              ),
            ],
            onRestore: _noopRestore,
            onPreview: (_) {
              previewed = true;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('View'));
    await tester.pump();

    expect(previewed, isTrue);
  });

  testWidgets('restoring a photo removes it from trash and updates count', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _TrashHarness(
            initialPhotos: <AssetEntity>[
              _buildAsset(
                id: '1',
                title: 'foto_a.jpg',
                createDateSecond: 1710000000,
              ),
              _buildAsset(
                id: '2',
                title: 'foto_b.jpg',
                createDateSecond: 1710100000,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Count: 2'), findsOneWidget);
    expect(find.text('foto_a.jpg'), findsOneWidget);
    expect(find.text('foto_b.jpg'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Restore').first);
    await tester.pump();

    expect(find.text('Count: 1'), findsOneWidget);
    expect(find.text('foto_b.jpg'), findsNothing);
    expect(find.text('foto_a.jpg'), findsOneWidget);
  });

  testWidgets('stats page renders historical totals', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: StatsPage(
          totalPhotosReviewed: 42,
          totalSpaceFreedBytes: 1610612736,
        ),
      ),
    );

    expect(find.text('Total photos reviewed'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('1.5 GB'), findsOneWidget);
  });
}

void _noopRestore(AssetEntity asset) {}

void _noopPreview(AssetEntity asset) {}

AssetEntity _buildAsset({
  required String id,
  required String title,
  required int createDateSecond,
  int typeInt = 1,
}) {
  return AssetEntity(
    id: id,
    typeInt: typeInt,
    width: 1200,
    height: 1600,
    title: title,
    createDateSecond: createDateSecond,
    modifiedDateSecond: createDateSecond,
  );
}

class _TrashHarness extends StatefulWidget {
  const _TrashHarness({required this.initialPhotos});

  final List<AssetEntity> initialPhotos;

  @override
  State<_TrashHarness> createState() => _TrashHarnessState();
}

class _TrashHarnessState extends State<_TrashHarness> {
  late final List<AssetEntity> _photos;

  @override
  void initState() {
    super.initState();
    _photos = List<AssetEntity>.from(widget.initialPhotos);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Text('Count: ${_photos.length}'),
        Expanded(
          child: TrashBottomSheet(
            photos: _photos,
            onRestore: (asset) {
              setState(() {
                _photos.removeWhere((item) => item.id == asset.id);
              });
            },
            onPreview: _noopPreview,
            onDeleteAll: () async {},
          ),
        ),
      ],
    );
  }
}
