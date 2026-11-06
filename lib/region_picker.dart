import 'package:flutter/material.dart';

import 'domain.dart';

class RegionPicker extends StatefulWidget {
  final BusRegion selected;
  const RegionPicker({super.key, required this.selected});
  @override
  State<RegionPicker> createState() => _RegionPickerState();
}

class _RegionPickerState extends State<RegionPicker> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final matches = BusRegion.values
        .where((r) => r.label.contains(_query.trim()))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '이용할 지역 선택',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: '지역 이름 검색',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('앱에 포함된 지역 중 일치하는 지역이 없습니다.'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final region = matches[i];
                        return ListTile(
                          title: Text(region.label),
                          subtitle: Text(region.source),
                          trailing: region == widget.selected
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(context, region),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
