part of 'main.dart';

void deliverySuccess(BuildContext context,{required bool rider}){
  final reduce=MediaQuery.disableAnimationsOf(context);
  final messenger=ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(
    duration:const Duration(seconds:3),
    behavior:SnackBarBehavior.floating,
    backgroundColor: rider?const Color(0xff104d3a):const Color(0xff56152f),
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)),
    content:Row(children:[
      TweenAnimationBuilder<double>(
        tween:Tween(begin:reduce?1.0:0.0,end:1.0),
        duration:reduce?Duration.zero:const Duration(milliseconds:850),
        builder:(context,t,child)=>SizedBox.square(dimension:62,child:Stack(
          alignment:Alignment.center,children:[
            Transform.scale(scale:Curves.easeOutBack.transform((t*2).clamp(0.0,1.0)),
              child:CircleAvatar(radius:26,backgroundColor:Colors.white,
                child:rider?null:const Icon(Icons.inventory_2_rounded,color:rose,size:30))),
            Positioned(right:rider?12:0,bottom:rider?12:0,
              child:CustomPaint(size:Size.square(rider?38:25),painter:_Tick((t*1.6-.6).clamp(0.0,1.0),rider))),
          ]))),
      const SizedBox(width:14),
      Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(rider?'Delivery confirmed':'Order delivered!',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold,color:Colors.white)),
        Text(rider?'Delivery code verified':'Thank you for shopping with COSMOS',style:const TextStyle(color:Colors.white)),
      ]))
    ])));
}

class _Tick extends CustomPainter {
  final double progress;
  final bool rider;
  _Tick(this.progress,this.rider);
  @override void paint(Canvas canvas,Size size){
    final w=size.width;
    if(!rider)canvas.drawCircle(Offset(w/2,w/2),w/2,Paint()..color=const Color(0xff18875e));
    final path=Path()..moveTo(w*.19,w*.51)..lineTo(w*.41,w*.73)..lineTo(w*.83,w*.28);
    final line=path.computeMetrics().first;
    canvas.drawPath(line.extractPath(0,line.length*progress),Paint()
      ..color=rider?const Color(0xff127650):Colors.white
      ..strokeWidth=w*.12..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round..style=PaintingStyle.stroke);
  }
  @override bool shouldRepaint(_Tick old)=>old.progress!=progress||old.rider!=rider;
}
