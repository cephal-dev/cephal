import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Builds the app's own native code on every platform: in C (`native/`), the
/// inner loops of the semantic model (FR-7.8) and of the graph's layout
/// (FR-8.5); in Rust (`rust/`), the encryption of the sync and of the vault.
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
    await const RustBuilder(
      assetName: 'native/crypto.dart',
      cratePath: 'rust',
      // The versions of Cargo.lock, whatever came out since.
      extraCargoBuildArgs: ['--locked'],
    ).run(input: input, output: output);
  });
}
