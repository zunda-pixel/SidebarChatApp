import subprocess,json,math,argparse,time
from pathlib import Path
parser=argparse.ArgumentParser(description='Capture native Messages material references from the standalone experiment')
parser.add_argument('--device',required=True);parser.add_argument('--output',type=Path,required=True)
args=parser.parse_args();D=args.device;out=args.output;out.mkdir(parents=True,exist_ok=True)
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',D,'com.example.SidebarGlassLab','data'],text=True).strip())
inspection=container/'Documents/inspection.txt'
inspection.unlink(missing_ok=True)
subprocess.run(['xcrun','simctl','launch','--terminate-running-process',D,'com.example.SidebarGlassLab'],check=True)
deadline=time.monotonic()+10
while not inspection.exists() and time.monotonic()<deadline:time.sleep(0.1)
report=inspection.read_text();assert 'runtime selectors: YES' in report and 'native equals public regular interactive glass: YES' in report,report
(out/'inspection.txt').write_text(report)
for orientation in ['portrait','landscape']:
 subprocess.run(['sim-use','ios','rotate','portrait' if orientation=='portrait' else 'landscape-left','--device',D],check=True)
 for appearance in ['light','dark']:
  subprocess.run(['xcrun','simctl','ui',D,'appearance',appearance],check=True)
  full=out/f'{orientation}-{appearance}.png'
  subprocess.run(['sim-use','screenshot','--device',D,'--output',str(full)],check=True)
  g=json.loads((container/'Documents/geometry.json').read_text());scale=g['scale'];y=math.floor((g['y']-1.5)*scale)
  marker=subprocess.check_output(['ffmpeg','-hide_banner','-loglevel','error','-i',str(full),'-vf',f"crop=iw:1:0:{math.floor((g['y']-10)*scale)}",'-pix_fmt','rgb24','-f','rawvideo','pipe:1'])
  first=next(i//3 for i in range(0,len(marker),3) if marker[i]<32 and 80<marker[i+1]<190 and marker[i+2]>220)
  x=first+int(2*scale)
  subprocess.run(['ffmpeg','-y','-hide_banner','-loglevel','error','-i',str(full),'-vf',f'crop={int(96*scale)}:{int(44*scale)}:{x}:{y}','-frames:v','1',str(out/f'{orientation}-{appearance}-material.png')],check=True)
  (out/f'{orientation}-{appearance}.json').write_text(json.dumps(g))
  print(orientation,appearance,g,flush=True)
