import 'package:flutter/material.dart';

import 'app_state.dart';
import 'core/liyals_files.dart';
import 'core/store.dart';
import 'ui/exercise_page.dart';
import 'ui/habits_page.dart';
import 'ui/liyals_page.dart';
import 'ui/theme.dart';
import 'ui/today_page.dart';
import 'ui/welcome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(DataStore.standard(), LiyalsFolders.standard())..init();
  runApp(DashboardApp(state: state));
}

class DashboardApp extends StatelessWidget {
  const DashboardApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dashboard',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _Root(state: state),
    );
  }
}

/// The app with the welcome screen laid over it until it is clicked away.
class _Root extends StatefulWidget {
  const _Root({required this.state});

  final AppState state;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool entered = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Built underneath so it is ready the moment the welcome screen opens up.
        ExcludeFocus(excluding: !entered, child: Shell(state: widget.state)),
        if (!entered)
          ListenableBuilder(
            listenable: widget.state,
            builder: (context, _) => WelcomeScreen(state: widget.state, onEnter: () => setState(() => entered = true)),
          ),
      ],
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.state});

  final AppState state;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  static const _titles = ['Today', 'Habits', 'Exercise', 'Liyals'];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final s = widget.state;
        return Scaffold(
          body: Row(
            children: [
              NavigationRail(
                backgroundColor: Palette.bg,
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => index = i),
                labelType: NavigationRailLabelType.all,
                indicatorColor: Palette.accent.withValues(alpha: 0.18),
                selectedIconTheme: const IconThemeData(color: Palette.accent),
                leading: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Icon(Icons.blur_on, color: Palette.accent, size: 30),
                ),
                destinations: const [
                  NavigationRailDestination(icon: Icon(Icons.check_circle_outline), label: Text('Today')),
                  NavigationRailDestination(icon: Icon(Icons.grid_view_rounded), label: Text('Habits')),
                  NavigationRailDestination(icon: Icon(Icons.fitness_center), label: Text('Exercise')),
                  NavigationRailDestination(icon: Icon(Icons.checkroom), label: Text('Liyals')),
                ],
              ),
              const VerticalDivider(width: 1, color: Palette.line),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(title: _titles[index], state: s),
                    const Divider(height: 1, color: Palette.line),
                    Expanded(child: _body(s)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(AppState s) {
    if (s.loading) return const Center(child: CircularProgressIndicator());
    if (s.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('Could not load data:\n${s.error}', style: const TextStyle(color: Colors.redAccent)),
        ),
      );
    }
    switch (index) {
      case 1:
        return HabitsPage(state: s);
      case 2:
        return ExercisePage(state: s);
      case 3:
        return LiyalsPage(state: s);
      default:
        return TodayPage(state: s);
    }
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.state});

  final String title;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const Spacer(),
          if (state.lastImport != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(state.lastImport!, style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ),
          IconButton(
            tooltip: 'Open imports folder',
            icon: const Icon(Icons.folder_open, color: Palette.muted),
            onPressed: state.openImportsFolder,
          ),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('Import latest export'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                final msg = await state.importLatest();
                messenger.showSnackBar(SnackBar(content: Text(msg)));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
              }
            },
          ),
        ],
      ),
    );
  }
}
