import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the app's own C code (`native/`) on every platform: the inner
/// loops of the semantic model (FR-7.8) and of the graph's layout (FR-8.5).
void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: 'cephal_kernels',
      assetName: 'native/kernels.dart',
      sources: ['native/kernels.c'],
      std: 'c11',
      // `sqrtf`, in a library of its own on these two.
      libraries: [
        if (const [OS.linux, OS.android].contains(input.config.code.targetOS))
          'm',
      ],
    ).run(input: input, output: output);
  });
}
