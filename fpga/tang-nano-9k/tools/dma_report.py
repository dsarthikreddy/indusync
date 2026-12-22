"""Build a local, offline viva replay from one successful bench run."""
import csv
import html
import json
from pathlib import Path

out = Path(__file__).resolve().parents[1] / "build" / "dma-scheduler"
log = (out / "result.txt").read_text(encoding="utf-16")
if not all(line in log for line in ("DMA AND SCHEDULER BOARD TESTS PASSED",
                                     "PASS Original classroom image responding, bench mode OFF")):
    raise SystemExit("Run the full board test successfully before making a report.")


def rows(name):
    with (out/name).open(encoding="utf8", newline="") as f:
        return list(csv.DictReader(f))


records = rows("dma.csv")
if len(records) != 64 or any(int(r["Record"]) != n or r["Check"] != "PASS"
                            for n, r in enumerate(records, 1)):
    raise SystemExit("Incomplete record trace")
events = rows("events.csv")
examples = {}
for row in events:
    examples.setdefault(row["Example"], []).append(row)
stamp = next(line for line in log.splitlines() if line.endswith(" run"))
page = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>InduSync | Tang Nano 9K bench results</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#eff4f8;color:#152d44;font:16px/1.45 'Segoe UI',sans-serif}
main{max-width:1100px;margin:auto;padding:24px}header,.flex{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px}
h1,h2,p{margin:0 0 8px}h1{font-size:30px;letter-spacing:-1px}h2{font-size:21px}
small,.sub{color:#52677a;font-size:14px}.tag{color:#06644a;background:#d5f5e8;font-weight:700;padding:6px 12px;border-radius:8px}
section{margin:16px 0;padding:20px;border:1px solid #d4dfe9;background:white;border-radius:14px}
button,select{font:inherit;padding:6px 12px;border-radius:6px;border:1px solid #a2b7cb;background:#f7fafc;color:#163454;cursor:pointer}
button:hover{background:#dae9fa}button:disabled{opacity:.45}
#slots{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin:12px 0}
.slot{border:1px solid #cbd8e5;padding:9px 14px;border-radius:9px;background:#f5f8fc}
.slot b{display:block;font-size:23px}.new{border:2px solid #18736a;background:#ddfaf2;color:#075944}
input{width:100%;accent-color:#14746e}#flow{display:flex;flex-wrap:wrap;gap:9px;margin:12px 0}
.item{background:#ecf3ff;border-left:4px solid #2865ac;border-radius:6px;padding:8px 14px}
.item b{display:block}summary{cursor:pointer;font-weight:600}pre{white-space:pre-wrap;overflow-wrap:anywhere}
code{overflow-wrap:anywhere}a{color:#185995;margin-right:16px}#note{font-weight:600;color:#11594b}
@media(max-width:680px){#slots{grid-template-columns:1fr 1fr}main{padding:10px}section{padding:12px}}
</style><main><header><div><small>INDUSYNC &nbsp; / &nbsp; TANG NANO 9K &nbsp; / &nbsp; USB BENCH TEST</small>
<h1>DMA &amp; event scheduling</h1></div><span class="tag">PASS &nbsp; Classroom restored</span></header>
<div class="sub">Saved replay &nbsp; · &nbsp; STAMP &nbsp; · &nbsp; Synthetic inputs, actual FPGA readback</div>
<section><div class="flex"><h2>1 &nbsp; Which event gets logged first?</h2><span class="tag">8 / 8 event types</span></div>
<label for="case">Choose a test &nbsp;</label><select id="case"></select>
<div id="flow"></div><p id="why"></p>
<small>Numbers show queue order. Times are in FPGA milliseconds. The scheduler orders log entries. Separate logic controls the exit.</small></section>
<section><div class="flex"><h2>2 &nbsp; How do 64 records fit in four slots?</h2><span class="tag">64 / 64 matched</span></div>
<p>The DMA copies each record into memory automatically. Click <b>Next</b> to see record 5 replace record 1.</p>
<div class="flex"><strong id="current"></strong><div><button id="prev">Back</button> <button id="next">Next</button> <button id="six">6 records</button> <button id="end">All 64</button></div></div>
<input aria-label="Record number" type="range" id="pos" min="1" max="64" value="4">
<div id="slots"></div><p id="note"></p>
<small>Replay reconstructed from the saved writes. The FPGA kept the newest four. The laptop saved every record.<br>
Each copy has 11 words of 32 bits each &nbsp; · &nbsp; 1 record number + 2 event words + 8 HMAC words</small>
<details><summary>See the selected record and its integrity tag</summary><code id="raw"></code></details></section>
<section><details><summary>Open the test output</summary><pre>LOGTEXT</pre></details>
<p class="sub">The bench uses a public test key and simulated room inputs. No physical door was tested.</p>
<a href="events.csv">Event order CSV</a><a href="dma.csv">DMA records CSV</a><a href="result.txt">Full text log</a></section></main>
<script>
const records=RECORDDATA, events=EVENTDATA;
const $=id=>document.getElementById(id), pos=$('pos'), choose=$('case');
const why={
'Exit + denied entry together':'Three requests arrived together. The exit was logged first, then the denied access attempt, then the sample.',
'Hazard input':'The input sample arrived first. On the next clock, emergency won over the fault and mode changes. The logical exit was enabled even in failsafe.',
'Heartbeat stopped':'When heartbeats stopped, the FPGA entered failsafe. It recorded the failsafe event before the fault and mode changes.',
'Heartbeat restarted':'The first late heartbeat briefly raised a timing flag. After regular beats returned, the controller entered recovery. A recovery command restored normal mode.',
'Queue overflow':'The test generated 40 events without reading the queue. Only the latest 32 remained. Reading them emptied the queue.'};
for(const name of Object.keys(why))choose.add(new Option(name,name));
function draw(){
 $('flow').replaceChildren();
 for(const row of events[choose.value]){
   const box=document.createElement('div'), label=document.createElement('b'), meta=document.createElement('small');
   box.className='item';label.textContent=row.Order+'  '+row.Event;
   meta.textContent=row['FPGA ms']+' ms  /  '+row.Mode;box.append(label,meta);$('flow').append(box)
 }
 $('why').textContent=why[choose.value]
}
function show(n){
 pos.value=n;const r=records[n-1];$('current').textContent='After record '+n+' of 64';
 $('slots').replaceChildren();$('prev').disabled=n===1;$('next').disabled=n===64;
 for(let i=0;i<4;i++){
   const last=records.slice(0,n).reverse().find(x=>Number(x.Slot)===i);
   const cell=document.createElement('div'), label=document.createElement('b');
   cell.className='slot'+(i===Number(r.Slot)?' new':'');cell.textContent='Slot '+i;
   label.textContent=last?'#'+last.Record:'Empty';cell.append(label);$('slots').append(cell)
 }
 $('note').textContent='Record '+n+(r.Replaces?' replaced #'+r.Replaces+' in ':' filled ')+'slot '+r.Slot+'.';
 $('raw').textContent='Event 0x'+r['Event hex']+' | HMAC '+r['HMAC SHA256']+' | '+r.Check;
}
choose.onchange=draw;pos.oninput=()=>show(+pos.value);$('prev').onclick=()=>show(+pos.value-1);
$('next').onclick=()=>show(+pos.value+1);$('six').onclick=()=>show(6);$('end').onclick=()=>show(64);
draw();show(4);
</script></html>"""
page = page.replace("STAMP", html.escape(stamp[:-4])).replace("LOGTEXT", html.escape(log))
for token, data in (("RECORDDATA", records), ("EVENTDATA", examples)):
    page = page.replace(token, json.dumps(data).replace("<", r"\u003c"))
(out / "Viva.html").write_text(page, encoding="utf8")
print("Open build/dma-scheduler/Viva.html to replay the results.")
