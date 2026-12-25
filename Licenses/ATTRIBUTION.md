# OpenSpeech components

OpenSpeech uses the FluidAudio Swift SDK, revision 7e73ea3099706a21cf06e478c4440d1e9cdd0830. FluidAudio is distributed under Apache License 2.0. Its upstream component notices accompany this file. [FluidAudio](https://github.com/FluidInference/FluidAudio/tree/7e73ea3099706a21cf06e478c4440d1e9cdd0830)

The embedded inference executable and dynamic libraries are from the macOS arm64 release of llama.cpp b13642. The MIT license accompanies this file. [llama.cpp](https://github.com/ggml-org/llama.cpp/releases/tag/b13642)

NVIDIA created Parakeet TDT 0.6B v3. Fluid Inference converted the weights to Core ML. This application distributes the published encoder, preprocessor, decoder, joint, and vocabulary files without changes under CC BY 4.0. It uses the INT8 v2 encoder. [NVIDIA model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) · [Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/tree/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

Utter's Qwen3-1.7B dictation fine-tune, published by hpal007, is the bundled cleanup model. The unchanged Q6_K GGUF comes from the Apache-2.0 model repository. Qwen3.5 alternatives use the Apache-2.0 Qwen models and Unsloth's Q4_K_M quantizations. Settings downloads the selected file from its pinned revision. The optional Transform model is Google's Gemma 4 E4B (Apache-2.0) in Unsloth's QAT Q4 quantization, downloaded from its pinned revision: [Gemma](https://huggingface.co/unsloth/gemma-4-E4B-it-qat-GGUF). [Utter model card](https://huggingface.co/hpal007/utter-dictation-cleanup-GGUF) · [Qwen](https://huggingface.co/Qwen) · [Unsloth](https://huggingface.co/unsloth)

The source verification fixtures include eight excerpts of LibriSpeech test-clean, © 2014 Vassil Panayotov, licensed CC BY 4.0. Files have been converted from FLAC to WAV. Original utterance identifiers are retained in filenames. Five short additional fixtures were synthesized locally with the macOS Samantha voice. [LibriSpeech corpus](https://www.openslr.org/12/)
