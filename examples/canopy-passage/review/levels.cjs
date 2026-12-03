const fs=require('node:fs');
const b=fs.readFileSync(process.argv[2]),sr=b.readUInt32LE(24),start=b.indexOf('data')+8;
const sample=(n,c)=>b.readInt16LE(start+(2*n+c)*2)/32768;
for(const [label,t0,t1] of [['forest',.5,12.5],['falls',13.9,25.9]]){
  let sum=0,peak=0,l=0,r=0,lr=0,low=0,high=0,previous=0,last=0,count=0;
  for(let i=Math.floor(t0*sr);i<Math.floor(t1*sr);i++){
    const a=sample(i,0),b=sample(i,1),v=(a+b)*.5;
    peak=Math.max(peak,Math.abs(a),Math.abs(b));sum+=a*a+b*b;
    l+=a*a;r+=b*b;lr+=a*b;
    previous+=(1-Math.exp(-2*Math.PI*310/sr))*(v-previous);
    last+=(1-Math.exp(-2*Math.PI*2600/sr))*(v-last);
    low+=previous*previous;high+=(v-last)**2;count++;
  }
  const db=x=>Math.round(10*Math.log10(Math.max(1e-14,x))*10)/10;
  console.log(label,{rmsDbfs:db(sum/(count*2)),peakDbfs:db(peak*peak),lowDb:db(low/count),
    upperDb:db(high/count),channelCorrelation:+(lr/Math.sqrt(l*r)).toFixed(3)});
}
