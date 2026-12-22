part of 'studio.dart';

typedef _FieldArea = ({int x,int z,double span});
typedef _Coordinate = ({double x,double z});

/// Move the current sample under the cursor immediately. Only commit the
/// camera to the sampling code after motion settles. The image, grid, cursor
/// and selection share one world-to-screen transform, including on resize.
class _FieldView extends StatefulWidget {
  final Uint8List image;
  final String name;
  final double width,height,minSpan,maxSpan,overscan;
  final _FieldArea area;
  final void Function(_FieldArea) sample;
  final void Function(_Coordinate)? pick,hover;
  final void Function(MapBounds?)? select;
  final MapBounds? selection;
  final int size;
  final bool grid;
  const _FieldView(this.image,this.name,this.width,this.height,this.area,this.sample,{
    this.pick,this.hover,this.select,this.selection,this.grid=false,this.size=512,
    this.minSpan=4,this.maxSpan=65536,this.overscan=1,super.key,
  });
  @override
  State<_FieldView> createState()=>_FieldViewState();
}

class _FieldViewState extends State<_FieldView>{
  Timer? timer;
  double dx=0,dy=0,zoom=1;
  _Coordinate? start,end;
  double get side=>math.max(widget.width,widget.height)*widget.overscan;
  double get unit=>side*zoom/widget.area.span;
  _Coordinate world(double x,double y)=>(
    x:widget.area.x+(x-widget.width/2-dx)/unit,
    z:widget.area.z+(y-widget.height/2-dy)/unit,
  );

  @override
  void didUpdateWidget(_FieldView previous){
    super.didUpdateWidget(previous);
    if(widget.area!=previous.area || widget.name!=previous.name){
      timer?.cancel();
      zoom=1;
      dx=dy=0;
      start=end=null;
    }
  }

  @override
  void dispose(){timer?.cancel();super.dispose();}

  void schedule(){
    timer?.cancel();
    timer=Timer(const Duration(milliseconds:105),(){
      final center=world(widget.width/2,widget.height/2);
      final target=(x:center.x.round().clamp(-30000000,30000000),
        z:center.z.round().clamp(-30000000,30000000),
        span:(widget.area.span/zoom).clamp(widget.minSpan,widget.maxSpan));
      if(target!=widget.area) {
        widget.sample(target);
      } else {
        setState((){dx=dy=0;zoom=1;});
      }
    });
  }

  void pan(double x,double y){
    setState((){dx+=x;dy+=y;});
    schedule();
  }

  void wheel(double x,double y,double delta){
    final scale=(zoom*math.exp(-delta/460)).clamp(
        widget.area.span/widget.maxSpan,widget.area.span/widget.minSpan);
    final k=scale/zoom;
    if(k==1) return;
    setState((){
      dx+=(x-widget.width/2-dx)*(1-k);
      dy+=(y-widget.height/2-dy)*(1-k);
      zoom=scale;
    });
    schedule();
  }

  _Coordinate cell(double x,double y){
    final p=world(x,y);
    return (
      x:((.5+(p.x-widget.area.x)/widget.area.span)*widget.size).clamp(0.0,widget.size.toDouble()),
      z:((.5+(p.z-widget.area.z)/widget.area.span)*widget.size).clamp(0.0,widget.size.toDouble()),
    );
  }
  MapBounds? box(){
    final a=start,b=end;
    if(a==null || b==null) return widget.selection;
    final x0=math.min(a.x,b.x).floor(),z0=math.min(a.z,b.z).floor();
    final x1=math.max(a.x,b.x).ceil(),z1=math.max(a.z,b.z).ceil();
    return x1>x0 && z1>z0 ? MapBounds(x0,z0,x1,z1) : null;
  }

  Iterable<Widget> lines(double x,double y) sync* {
    final step=unit>1/.55 ? 16 : unit<1/12 ? 2048 : 512;
    final spacing=step*unit;
    for(double u=(x-widget.area.x*unit)%spacing;u<widget.width;u+=spacing) {
      yield Positioned(left:u,top:0,bottom:0,width:1,child:Container(color:const Color(0x600f1620)));
    }
    for(double v=(y-widget.area.z*unit)%spacing;v<widget.height;v+=spacing) {
      yield Positioned(top:v,left:0,right:0,height:1,child:Container(color:const Color(0x600f1620)));
    }
  }

  @override
  Widget build(BuildContext context){
    final w=widget.width,h=widget.height;
    final cx=w/2+dx,cy=h/2+dy,px=side*zoom,scale=px/widget.size;
    final left=cx-px/2,top=cy-px/2;
    final selecting=widget.select!=null;
    return previewCanvas(widget.name, SizedBox(width:w,height:h,child:Stack(clipOverflow:true,children:[
      SizedBox(width:w,height:h),
      Positioned(left:left,top:top,width:px,height:px,child:
        Image.memory(widget.image,width:px,height:px,alt:'${widget.name} field')),
      Positioned.fill(child:Stack(children:[
      SizedBox(width:w,height:h),
      if(widget.grid) ...lines(cx,cy),
      if(box() case final r?) Positioned(
        left:left+r.x0*scale,top:top+r.z0*scale,
        width:math.max(2,(r.x1-r.x0)*scale),height:math.max(2,(r.z1-r.z0)*scale),
        child:Container(decoration:BoxDecoration(color:const Color(0x353574f0),
          border:Border.all(color:const Color(0xffdceaff),width:1.5)))),
      ])),
      Positioned.fill(child:Surface(null,w,h,widget.name,
        pick:(x,y)=>widget.pick?.call(cell(x,y)),
        hover:widget.hover==null ? null : (x,y)=>widget.hover!(cell(x,y)),
        wheelAt:wheel,pan:pan,
        clearSelection:selecting ? () {
          setState((){start=end=null;});
          widget.select!(null);
        } : null,
        dragStart:(x,y){
          start=selecting ? cell(x,y) : (x:x,z:y);
        },
        dragUpdate:(x,y){
          if(start==null) return;
          if(selecting){
            setState(()=>end=cell(x,y));
          }else{
            pan(x-start!.x,y-start!.z);
            start=(x:x,z:y);
          }
        },
        dragEnd:(cancelled){
          final selected=box();
          final commit=selecting && !cancelled && start!=null && end!=null && selected!=null;
          setState((){start=end=null;});
          if(commit) widget.select!(selected);
        },
      ).widget()),
    ])));
  }
}
