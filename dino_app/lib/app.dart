import 'package:material_ui/material_ui.dart';

import 'router/app_router.dart';
import 'theme/strata_scroll_behavior.dart';
import 'theme/strata_theme.dart';

class StrataApp extends StatelessWidget {
  StrataApp({super.key});

  final _router = createAppRouter();

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Deep Time',
      debugShowCheckedModeBanner: false,
      theme: StrataTheme.light(),
      scrollBehavior: const StrataScrollBehavior(),
      routerConfig: _router,
    );
  }
}
