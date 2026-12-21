import 'package:flutter/material.dart';

import '../../data/promo_product_catalog.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';

class ProductCatalogScreen extends StatefulWidget {
  const ProductCatalogScreen({
    super.key,
    this.initialCatalog,
    this.selectionMode = false,
  });

  final PromoCatalogId? initialCatalog;

  /// When true, tapping a product returns `({PromoProductItem item, Set<PromoCatalogId> catalogs})`
  /// back to the caller (e.g., PaymentPlannerScreen).
  final bool selectionMode;

  @override
  State<ProductCatalogScreen> createState() => _ProductCatalogScreenState();
}

class _ProductCatalogScreenState extends State<ProductCatalogScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  PromoCatalogId? _selectedCatalog;
  String? _selectedCategory;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selectedCatalog = widget.initialCatalog;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<({PromoCatalogId catalog, PromoProductItem item})> _filteredEntries() {
    final q = _query.trim().toLowerCase();
    final catalogs = _selectedCatalog != null
        ? [_selectedCatalog!]
        : PromoCatalogId.values;

    final list = <({PromoCatalogId catalog, PromoProductItem item})>[];
    for (final cat in catalogs) {
      for (final item in PromoProductCatalog.productsFor(cat)) {
        if (_selectedCategory != null && item.category != _selectedCategory) {
          continue;
        }
        if (q.isEmpty ||
            item.name.toLowerCase().contains(q) ||
            item.indexCode.contains(q) ||
            (item.ean?.contains(q) ?? false) ||
            item.category.toLowerCase().contains(q)) {
          list.add((catalog: cat, item: item));
        }
      }
    }
    return list;
  }

  Set<String> _availableCategories() {
    final catalogs = _selectedCatalog != null
        ? [_selectedCatalog!]
        : PromoCatalogId.values;
    final cats = <String>{};
    for (final c in catalogs) {
      for (final item in PromoProductCatalog.productsFor(c)) {
        cats.add(item.category);
      }
    }
    return cats;
  }

  Set<PromoCatalogId> _catalogsSupportingIndex(String indexCode) {
    final supported = <PromoCatalogId>{};
    for (final c in PromoCatalogId.values) {
      if (PromoProductCatalog.productsFor(c)
          .any((p) => p.indexCode == indexCode)) {
        supported.add(c);
      }
    }
    return supported;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _filteredEntries();
    final categories = _availableCategories().toList();
    final colors = AppColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.selectionMode
              ? 'Wybierz produkt'
              : (_selectedCatalog?.shortLabel ?? 'Katalog produktów'),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Szukaj produktu, marki lub EAN...',
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Wyczyść wyszukiwanie',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Wszystkie promocje'),
                        selected: _selectedCatalog == null,
                        onSelected: (_) => setState(() {
                          _selectedCatalog = null;
                          _selectedCategory = null;
                        }),
                      ),
                      const SizedBox(width: 8),
                      for (final cat in PromoCatalogId.values) ...[
                        ChoiceChip(
                          label: Text(cat.shortLabel),
                          selected: _selectedCatalog == cat,
                          onSelected: (_) => setState(() {
                            _selectedCatalog = cat;
                            _selectedCategory = null;
                          }),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('Wszystkie działy'),
                        selected: _selectedCategory == null,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = null),
                      ),
                      const SizedBox(width: 8),
                      for (final c in categories) ...[
                        FilterChip(
                          label: Text(c),
                          selected: _selectedCategory == c,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = c),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text(
                  'Znaleziono: ${entries.length} pozycji',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.mutedText,
                  ),
                ),
                const Spacer(),
                if (widget.selectionMode)
                  Text(
                    'Kliknij produkt, aby dobrać karty',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.accentText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Brak produktów pasujących do wyszukiwania.',
                        style: TextStyle(color: colors.mutedText),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final item = entry.item;
                      final badgeColor = switch (entry.catalog) {
                        PromoCatalogId.milkaNussbeisserGaming => colors.isDark
                            ? const Color(0xFFCE93D8)
                            : const Color(0xFF6A1B9A),
                        PromoCatalogId.sevenDaysGaming => colors.isDark
                            ? const Color(0xFF90CAF9)
                            : const Color(0xFF1565C0),
                        PromoCatalogId.mondelezMikolaj => colors.isDark
                            ? const Color(0xFFEF9A9A)
                            : const Color(0xFFB71C1C),
                        PromoCatalogId.pepsiGrajOSzame => colors.isDark
                            ? const Color(0xFF64B5F6)
                            : const Color(0xFF004B93),
                      };

                      return Card(
                        child: ListTile(
                          onTap: widget.selectionMode
                              ? () {
                                  final supported = _catalogsSupportingIndex(
                                    item.indexCode,
                                  );
                                  Navigator.of(context).pop((
                                    item: item,
                                    catalogs: supported,
                                  ));
                                }
                              : null,
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              if (item.nominalGrosze != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.subtleSurface,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    AppFormatters.grosze(item.nominalGrosze!),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.accentText,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    entry.catalog.shortLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                                Text(
                                  item.category,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.mutedText,
                                  ),
                                ),
                                Text(
                                  'ID: ${item.indexCode}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: colors.mutedText,
                                  ),
                                ),
                                if (item.ean != null)
                                  Text(
                                    'EAN: ${item.ean}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                      color: colors.mutedText,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          trailing: widget.selectionMode
                              ? Icon(
                                  Icons.arrow_forward_ios,
                                  size: 16,
                                  color: colors.accentText,
                                )
                              : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
