import 'package:flutter/material.dart';

class Avatar extends StatelessWidget {
  final String name;
  final String? url;
  final String kind;
  final double radius;
  const Avatar({
    super.key,
    required this.name,
    this.url,
    this.kind = 'direct',
    this.radius = 24,
  });

  @override
  Widget build(BuildContext context) {
    if (url != null && url!.isNotEmpty) {
      return CircleAvatar(radius: radius, backgroundImage: NetworkImage(url!));
    }
    if (kind == 'group') {
      return CircleAvatar(radius: radius, child: const Icon(Icons.group));
    }
    if (kind == 'channel') {
      return CircleAvatar(radius: radius, child: const Icon(Icons.campaign));
    }
    return CircleAvatar(
      radius: radius,
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
    );
  }
}
