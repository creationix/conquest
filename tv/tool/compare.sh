#!/bin/sh
# Read a trusted, compatible ai.dart snapshot from stdin. Both policies use
# today's rules and types. Run from tv/ after flutter pub get.
set -eu
mkdir -p .dart_tool
dir=$(mktemp -d .dart_tool/compare.XXXXXX)
trap 'rm -f "$dir/board_policy.dart" "$dir/reference.dart" "$dir/run.dart"; rmdir "$dir"' EXIT
sed "s|^import '\([a-z_]*\.dart\)'|import 'package:conquest_tv/engine/\1'|" > "$dir/reference.dart"
if grep -q "part 'board_policy.dart'" "$dir/reference.dart"; then
  sed "s|part of 'ai.dart'|part of 'reference.dart'|" lib/engine/board_policy.dart > "$dir/board_policy.dart"
fi
cat > "$dir/run.dart" <<'DART'
import '../../tool/campaigns.dart' as arena;
import '../../tool/trade_audit.dart';
import 'reference.dart' as old;
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single.startsWith('--trades=')) {
    auditTrades(old.chooseAction, int.parse(args.single.substring(9)));
  } else {
    await arena.runCampaigns(args, reference: old.chooseAction);
  }
}
DART
dart run "$dir/run.dart" "$@"
