import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/generic/form.dart';
import 'package:hutieu_mobile/odoo.dart';

class BrothOdoo extends Odoo {
  final searches = <Map<String, dynamic>>[];
  BrothOdoo() : super(Uri.parse('http://localhost:8069'));

  @override
  Future<dynamic> rpc(String path, Map<String, dynamic> params) async {
    final args = Map<String, dynamic>.from(params['kwargs'] as Map);
    final method = params['method'];
    if (method == 'mobile_name_search') {
      searches.add(args);
      return switch (args['model']) {
        'stock.warehouse' => [
          {'id': 8, 'name': 'Kho mới'},
        ],
        'mrp.bom' => [
          {'id': 5, 'name': 'Công thức kho mới'},
        ],
        _ => [
          {'id': 9, 'name': 'Xương ống heo'},
        ],
      };
    }
    expect(method, 'mobile_read');
    final isLine = args['model'] == 'hutieu.broth.batch.line';
    return {
      'can_write': true,
      'values': {
        'warehouse_id': {'raw': 2, 'display': 'Kho cũ'},
        'product_id': {'raw': isLine ? false : 3, 'display': 'Nước lèo'},
        'company_id': {'raw': 1},
        'bom_id': {'raw': 4, 'display': 'Công thức kho cũ'},
      },
      'view': {
        'form': {
          'sections': [
            {
              'items': isLine
                  ? [
                      {
                        'name': 'product_id',
                        'type': 'many2one',
                        'relation': 'product.product',
                        'string': 'Nguyên liệu',
                        'picker_fields': [],
                      },
                    ]
                  : [
                      {
                        'name': 'warehouse_id',
                        'type': 'many2one',
                        'relation': 'stock.warehouse',
                        'string': 'Chi nhánh',
                      },
                      {
                        'name': 'bom_id',
                        'type': 'many2one',
                        'relation': 'mrp.bom',
                        'string': 'Công thức',
                        'picker_fields': [
                          'product_id',
                          'warehouse_id',
                          'company_id',
                        ],
                      },
                    ],
            },
          ],
        },
      },
    };
  }
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Broth pickers scope requests on $platform', (tester) async {
      final api = BrothOdoo();
      const batch = 'hutieu.broth.batch';
      const line = 'hutieu.broth.batch.line';

      Future<void> openForm(String model) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(model),
            theme: ThemeData(platform: platform),
            home: RecordForm(api: api, model: model),
          ),
        );
        await tester.pumpAndSettle();
      }

      await openForm(batch);
      await tester.tap(find.text('Kho cũ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kho mới'));
      await tester.pumpAndSettle();
      expect(find.text('Công thức kho cũ'), findsNothing);
      await tester.tap(find.byIcon(Icons.arrow_drop_down).last);
      await tester.pumpAndSettle();
      expect(find.text('Công thức kho mới'), findsOneWidget);
      expect(api.searches.last['source'], {
        'model': batch,
        'field': 'bom_id',
        'values': {'product_id': 3, 'warehouse_id': 8, 'company_id': 1},
      });
      await tester.tap(find.text('Công thức kho mới'));
      await tester.pumpAndSettle();

      await openForm(line);
      await tester.tap(find.byIcon(Icons.arrow_drop_down).last);
      await tester.pumpAndSettle();
      expect(find.text('Xương ống heo'), findsOneWidget);
      expect(api.searches.last['source'], {
        'model': line,
        'field': 'product_id',
        'values': {},
      });
    });
  }
}
