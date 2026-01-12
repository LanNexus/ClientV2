import 'package:flutter/material.dart';
import '../widgets/custom_title_bar.dart';

/// A scaffold wrapper that includes the custom title bar
/// Use this instead of Scaffold in your pages for consistent title bar
class TitleBarScaffold extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? drawer;
  final Widget? bottomNavigationBar;
  final Color? backgroundColor;
  final PreferredSizeWidget? appBar;
  final Widget? leading;

  const TitleBarScaffold({
    super.key,
    required this.title,
    required this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.drawer,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.appBar,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      drawer: drawer,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
      body: Column(
        children: [
          CustomTitleBar(title: title, leading: leading),
          if (appBar != null) appBar!,
          Expanded(child: body),
        ],
      ),
    );
  }
}
