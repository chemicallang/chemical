import json, subprocess, sys, statistics, os
root="/home/wakaztahir/work/Chemical/chemical"
font=root+"/lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
after=root+"/lang/tests/ui_bench/build/ui_bench_release_fast_llvm.exe"
before="/tmp/opencode/before_llvm.exe"
scenes=["empty","static-1k","components-1k","list-100k","media-grid","chart-10k","chat-10k"]
def args(scene):
    out=subprocess.check_output(["python3",root+"/scripts/ui_bench.py","scene-args","--scene",root+f"/lang/tests/ui_bench/scenes/{scene}.json"], text=True)
    return out.split()
res={}
for scene in scenes:
    a=args(scene)
    for tag,exe in (("before",before),("after",after)):
        p50s=[];p99s=[]
        for i in range(3):
            r=subprocess.run([exe,"--scenario",scene,"--json","--profile","p","--build","release_fast","--font",font]+a,capture_output=True,text=True)
            d=json.loads(r.stdout)
            s=sorted(d["samples_us"])
            p50s.append(s[len(s)//2]); p99s.append(s[-1])
        res[(scene,tag)]=(statistics.median(p50s),statistics.median(p99s),min(p50s),max(p99s))
print(f"{'scene':14} {'before p50':>10} {'after p50':>10} {'speedup':>8} {'before p99':>10} {'after p99':>10} {'speedup':>8}")
for scene in scenes:
    b=res[(scene,"before")]; a=res[(scene,"after")]
    print(f"{scene:14} {b[0]:10.0f} {a[0]:10.0f} {b[0]/a[0]:8.2f}x {b[1]:10.0f} {a[1]:10.0f} {b[1]/a[1]:8.2f}x")
