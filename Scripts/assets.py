#!/usr/bin/env python3
"""Fetch pinned model artifacts and verify each file before publishing it."""
import argparse, concurrent.futures, hashlib, json, pathlib, subprocess, urllib.request, uuid
P = argparse.ArgumentParser()
P.add_argument("folder", type=pathlib.Path)
P.add_argument("models", nargs="+", choices=["speech", "0.8B", "2B", "4B", "Utter", "Cohere2", "CohereNano"])
args = P.parse_args()
sources = {
    "Cohere2": ("FluidInference/cohere-transcribe-2.0-coreml", "3f6bb6d6f043ce1b3f642a1e879f3aea01ece01c", "f16"),
    "CohereNano": ("FluidInference/cohere-transcribe-2.0-nano-coreml", "e7abe35295a4d6e7cea3d8c81655f7223f10b31f", "q8"),
    "speech": ("FluidInference/parakeet-tdt-0.6b-v3-coreml", "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe", None),
    "0.8B": ("unsloth/Qwen3.5-0.8B-GGUF", "6ab461498e2023f6e3c1baea90a8f0fe38ab64d0", "Qwen3.5-0.8B-Q4_K_M.gguf"),
    "2B": ("unsloth/Qwen3.5-2B-GGUF", "f6d5376be1edb4d416d56da11e5397a961aca8ae", "Qwen3.5-2B-Q4_K_M.gguf"),
    "4B": ("unsloth/Qwen3.5-4B-GGUF", "e87f176479d0855a907a41277aca2f8ee7a09523", "Qwen3.5-4B-Q4_K_M.gguf"),
    "Utter": ("hpal007/utter-dictation-cleanup-GGUF", "68bbbf5589c85cbb18818c3a0609cfc90eb63dd5", "utter-dictation-cleanup-qwen-q6_k.gguf"),
}
def download(task):
    url, path, blob = task
    path.parent.mkdir(parents=True, exist_ok=True)
    def valid(p):
        if not p.is_file() or p.stat().st_size != blob["size"]: return False
        lfs = blob.get("lfs")
        digest = hashlib.sha256() if lfs else hashlib.sha1()
        if not lfs: digest.update(("blob %d\x00" % blob["size"]).encode())
        with p.open("rb") as f:
            for chunk in iter(lambda:f.read(4*1024*1024),b""): digest.update(chunk)
        return digest.hexdigest() == (lfs["sha256"] if lfs else blob["blobId"])
    if valid(path): return
    temp = path.with_name(path.name+"."+uuid.uuid4().hex+".part")
    try:
        subprocess.run(["/usr/bin/curl","-q","-fLsS","--retry","4",url,"-o",str(temp)],check=True)
        if not valid(temp): raise ValueError("Integrity mismatch: "+path.name)
        temp.replace(path)
        print("Verified", path.name,flush=True)
    finally: temp.unlink(missing_ok=True)
tasks = []
for key in args.models:
    repo, rev, filename = sources[key]
    with urllib.request.urlopen(f"https://huggingface.co/api/models/{repo}/revision/{rev}?blobs=true") as response:
        data=json.load(response)
    included=0
    for blob in data["siblings"]:
        file=blob["rfilename"]
        if key.startswith("Cohere"):
            parts = file.split("/")
            if len(parts)<2 or parts[0]!=filename or parts[1] not in ["cohere_encoder_v3.mlmodelc","cohere_decoder_cache_external_v5.mlmodelc","cohere_cross_kv.mlmodelc","vocab.json"]: continue
            target=args.folder/key/("/".join(parts[1:]))
        elif key == "speech":
            if file.split("/")[0] not in ["Preprocessor.mlmodelc","Encoder_v2.mlmodelc","Decoder.mlmodelc","JointDecisionv3.mlmodelc","parakeet_vocab.json"]: continue
            target=args.folder/"Speech"/file
        elif file == filename: target=args.folder/file
        else: continue
        included+=1
        tasks.append((f"https://huggingface.co/{repo}/resolve/{rev}/{file}?download=true",target,blob))
    if not included: raise ValueError(f"Missing files in {repo}")
with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool: list(pool.map(download,tasks))
