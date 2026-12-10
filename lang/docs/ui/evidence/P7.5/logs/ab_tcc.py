import json, subprocess, statistics
root="/home/wakaztahir/work/Chemical/chemical"
font=root+"/lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
after=root+"/lang/tests/ui_bench/build/ui_bench_release_fast_tcc.exe"
before="/tmp/opencode/before_tcc.exe"
scenes=["empty","static-1k","components-1k","list-100k","media-grid","chart-10k","chat-10k"]
def args(scene):
    out=subprocess.check_output(["python3",root+"/scripts/ui_bench.py","scene-args","--scene",root+f"/lang/tests/ui_bench/scenes/{scene}.json"], text=True)
    return out.split()
print(f"{'scene':14} {'before p50':>10} {'after p50':>10} {'speedup':>8} {'before p99':>10} {'after p99':>10} {'speedup':>8}")
for scene in scenes:
    a=args(scene)
    vals={}
    for tag,exe in (("before",before),("after",after)):
        p50=[];p99=[]
        for i in range(3):
            r=subprocess.run([exe,"--scenario",scene,"--json","--profile","p","--build","release_fast","--font",font]+a,capture_output=True,text=True)
            d=json.loads(r.stdout); s=sorted(d["samples_us"])
            p50.append(s[len(s)//2]); p99.append(s[-1])
        vals[tag]=(statistics.median(p50),statistics.median(p99))
    b=vals["before"]; c=vals["after"]
    print(f"{scene:14} {b[0]:10.0f} {c[0]:10.0f} {b[0]/c[0]:8.2f}x {b[1]:10.0f} {c[1]:10.0f} {b[1]/c[1]:8.2f}x")
