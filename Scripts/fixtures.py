#!/usr/bin/env python3
"""Build short dictation fixtures and select one human reading per speaker."""
import argparse, json, pathlib, subprocess
p=argparse.ArgumentParser()
p.add_argument("folder",type=pathlib.Path)
p.add_argument("librispeech",type=pathlib.Path,nargs="?")
a=p.parse_args()
audio=a.folder/"Audio";audio.mkdir(parents=True,exist_ok=True)
samples=[]
def wav(source, name, text, group):
    file=audio/(name+".wav")
    subprocess.run(["afconvert",str(source),"-f","WAVE","-d","LEI16@16000","-c","1",str(file)],check=True)
    samples.append(dict(file="Audio/"+file.name,expected=text,group=group))
for i,text in enumerate(["Hello comma John period","Um let's schedule it for Tuesday actually no Wednesday at five period","What is an Oxford comma question mark","Please keep the invoice on file","Send the report to Priya on Friday"]):
    source=audio/"fixture.aiff"
    subprocess.run(["say","-v","Samantha","-r","165","-o",str(source),text],check=True)
    wav(source,"dictation-"+str(i+1),text,"macOS Samantha (synthetic)")
    source.unlink()
if a.librispeech is None:
    raise SystemExit(0)
speakers=sorted(d for d in a.librispeech.iterdir() if d.is_dir())
for speaker in speakers[::max(1,len(speakers)//8)][:8]:
    transcript=sorted(speaker.rglob("*.trans.txt"))[0]
    name,text=transcript.read_text().splitlines()[0].split(" ",1)
    wav(transcript.parent/(name+".flac"),name,text,"LibriSpeech test-clean (human)")
(a.folder/"audio.json").write_text(json.dumps(samples,indent=2))

