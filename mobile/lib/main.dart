import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

typedef RowData = Map<String,dynamic>;
const rose=Color(0xff9d2953);
const ink=Color(0xff351d2c);
String money(num n)=>'₹${(n/100).toStringAsFixed(2)}';

class StoreApi {
 final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
 String? token;
 static const base=String.fromEnvironment('API_URL',defaultValue:'http://10.0.2.2:5000');
 Future<dynamic> request(String path,[RowData? body,String? method]) async {
  final req=await client.openUrl(method??(body==null?'GET':'POST'),Uri.parse('$base/api/$path'));
  if(token!=null)req.headers.set('Authorization','Bearer $token');
  if(body!=null){
   req.headers.contentType=ContentType.json;
   req.add(utf8.encode(jsonEncode(body)));
  }
  final res=await req.close().timeout(const Duration(seconds:25));
  final data=jsonDecode(await utf8.decodeStream(res).timeout(const Duration(seconds:15)));
  if(res.statusCode>=400)throw Exception(data['message']);
  return data;
 }
}

void main()=>runApp(MaterialApp(title:'COSMOS',debugShowCheckedModeBanner:false,
 theme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:rose,primary:rose),scaffoldBackgroundColor:const Color(0xfffffaf8),
 inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:Colors.white,border:OutlineInputBorder(borderRadius:BorderRadius.circular(18),borderSide:BorderSide.none)),
 filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(minimumSize:const Size(44,50)))),
 home:const Shop()));

class Shop extends StatefulWidget{
 const Shop({super.key});
 @override State<Shop> createState()=>_Shop();
}
class _Shop extends State<Shop>{
 final api=StoreApi();
 final search=TextEditingController(),phone=TextEditingController(),password=TextEditingController(),name=TextEditingController(),street=TextEditingController(),pin=TextEditingController(),note=TextEditingController();
 final cart=<String,RowData>{};
 List<RowData> products=[],orders=[];
 RowData store={},user={};
 String issue='',key='';
 int tab=0,page=0,version=0;
 bool busy=false,loading=false,more=false,signup=false,savedOnly=false;
 Timer? debounce,poll;
 @override void initState(){
  super.initState();
  load();
  poll=Timer.periodic(const Duration(seconds:12),(_){if(tab==2&&user.isNotEmpty&&!busy)track();});
 }
 @override void dispose(){
  debounce?.cancel();poll?.cancel();api.client.close(force:true);
  for(final c in [search,phone,password,name,street,pin,note]){c.dispose();}
  super.dispose();
 }
 String message(Object e)=>e is SocketException||e is TimeoutException?'Cannot reach the store. Check your connection.':e.toString().replaceFirst('Exception: ','');
 Future<void> run(Future<void> Function() fn)async{
  if(busy)return;
  setState((){busy=true;issue='';});
  try{await fn();}catch(e){if(mounted)setState(()=>issue=message(e));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> load([bool next=false])async{
  final id=++version;
  setState((){loading=true;issue='';});
  try{
   final n=next?page+1:0;
   final result=await Future.wait([api.request('store'),api.request('products?page=$n&q=${Uri.encodeQueryComponent(search.text.trim())}')]);
   if(!mounted||id!=version)return;
   final items=List<RowData>.from(result[1]);
   setState((){store=result[0];page=n;more=items.length==32;products=[if(next)...products,...items];});
  }catch(e){if(mounted&&id==version)setState(()=>issue=message(e));}
  finally{if(mounted&&id==version)setState(()=>loading=false);}
 }
 void quantity(RowData p,int amount){
  final id=p['_id'];
  if(amount>p['stock'])return;
  setState((){
   key='';
   if(amount<1){cart.remove(id);}else{cart[id]={...p,'qty':amount};}
  });
 }
 Widget art(RowData p){
  final color=[const Color(0xfff7d8d4),const Color(0xfff2e4cb),const Color(0xffdfd6ea),const Color(0xffd5ebe4)][p['name'].length%4];
  Widget placeholder()=>Center(child:Container(width:58,height:94,decoration:BoxDecoration(borderRadius:BorderRadius.circular(13),gradient:LinearGradient(colors:[Colors.white,color,Colors.white]),boxShadow:[BoxShadow(color:ink.withAlpha(28),blurRadius:10,offset:const Offset(4,7))]),child:Column(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Container(height:23,decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(6))),const Text('C',style:TextStyle(fontFamily:'serif',fontSize:26)),const SizedBox(height:12)])));
  return ColoredBox(color:color,child:(p['image']??'').isEmpty?placeholder():Image.network(p['image'],fit:BoxFit.cover,cacheWidth:480,errorBuilder:(_,e,s)=>placeholder()));
 }
 void choose(List<RowData> variants){
  var p=variants.first;
  showModalBottomSheet(context:context,isScrollControlled:true,useSafeArea:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,change)=>SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(height:180,child:art(p)),title(p['name']),Text(p['brand']),
   Wrap(spacing:8,children:[for(final v in variants)ChoiceChip(label:Text(v['variant']),selected:v==p,onSelected:(_)=>change(()=>p=v))]),
   Text("${p['stock']} available"),const SizedBox(height:14),
   FilledButton(onPressed:(cart[p['_id']]?['qty']??0)>=p['stock']?null:(){quantity(p,(cart[p['_id']]?['qty']??0)+1);Navigator.pop(ctx);},child:Text("Add to bag · ${money(p['price'])}"))
  ]))));
 }
 Widget title(String text)=>Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(text,style:const TextStyle(fontSize:25,color:ink,fontFamily:'serif',fontWeight:FontWeight.w600)));
 Widget home(){
  final groups=<String,List<RowData>>{};
  for(final p in products){
   if(savedOnly&&!(user['saved']??[]).contains(p['_id']))continue;
   (groups["${p['brand']}|${p['name']}"]??=[]).add(p);
  }
  final cards=groups.values.toList();
  return RefreshIndicator(onRefresh:load,child:CustomScrollView(physics:const AlwaysScrollableScrollPhysics(),slivers:[
   SliverToBoxAdapter(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    TextField(controller:search,onChanged:(_){debounce?.cancel();debounce=Timer(const Duration(milliseconds:320),load);},decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search makeup, skincare, brands')),
    const SizedBox(height:16),
    Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[ink,rose])),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     const Text('THE BEAUTY EDIT',style:TextStyle(letterSpacing:3,color:Colors.white70,fontSize:11)),const SizedBox(height:10),
     const Text('Local favourites,\nto your door.',style:TextStyle(fontFamily:'serif',fontSize:30,height:1.1,color:Colors.white)),const SizedBox(height:12),
     Text(store['open']==true?"About ${store['minutes']} min · Pay on delivery":"Store currently closed",style:const TextStyle(color:Colors.white))])),
    Row(children:[Expanded(child:title(savedOnly?'Saved':'Shop the collection')),if(user.isNotEmpty)IconButton(onPressed:()=>setState(()=>savedOnly=!savedOnly),icon:Icon(savedOnly?Icons.favorite:Icons.favorite_border,color:rose))]),
    if(loading)const LinearProgressIndicator(),if(!loading&&cards.isEmpty)const Text('No matches on this page.')
   ])),
   SliverGrid.builder(gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:245,mainAxisExtent:246,crossAxisSpacing:12,mainAxisSpacing:12),itemCount:cards.length,itemBuilder:(ctx,i){
    final list=cards[i],p=list.first;
    return Material(color:Colors.white,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>choose(list),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
     SizedBox(height:136,child:Stack(fit:StackFit.expand,children:[art(p),if(user.isNotEmpty)Positioned(right:0,child:IconButton(onPressed:()=>save(p),icon:Icon(user['saved'].contains(p['_id'])?Icons.favorite:Icons.favorite_border,color:rose)))])),
     Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(p['brand'],maxLines:1,style:const TextStyle(fontSize:11,color:rose)),Text(p['name'],maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),Text(list.length>1?'${list.length} options':p['variant'],maxLines:1),Text(money(p['price']),style:const TextStyle(fontWeight:FontWeight.bold))]))
    ])));
   }),
   if(more)SliverToBoxAdapter(child:TextButton(onPressed:loading?null:()=>load(true),child:const Text('Load more')))
  ]));
 }
 Widget field(TextEditingController c,String label,{bool secret=false,bool numeric=false})=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:TextField(controller:c,obscureText:secret,keyboardType:numeric?TextInputType.phone:TextInputType.text,decoration:InputDecoration(labelText:label)));
 Widget button(String label,Future<void> Function() fn)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),child:FilledButton(onPressed:busy?null:()=>run(fn),child:Text(label)));
 Widget login()=>ListView(children:[title(signup?'Create your account':'Welcome back'),if(signup)field(name,'Full name'),field(phone,'Mobile number',numeric:true),field(password,'Password · 8+ characters',secret:true),
 button(signup?'Register':'Sign in',()async{
 final b={'phone':phone.text.trim(),'name':name.text.trim(),'password':password.text.trim()};
 if(signup){await api.request('auth/signup',b);signup=false;}
 final r=await api.request('auth/login',b);
 if(r['user']['role']!='customer')throw Exception('Please use the staff dashboard.');
 api.token=r['token'];user=r['user'];password.clear();name.text=user['name'];
 if(user['addresses'].isNotEmpty){final a=user['addresses'][0];street.text=a['street'];pin.text=a['pin'];}
 if(tab==2)await track();
 }),TextButton(onPressed:()=>setState(()=>signup=!signup),child:Text(signup?'Already registered? Sign in':'Create account'))]);
 Future<void> save(RowData p)=>run(()async{
 final ids=List<String>.from(user['saved']);if(!ids.remove(p['_id']))ids.add(p['_id']);
 user=await api.request('me',{'saved':ids},'PUT');
 });
 Widget address()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 title('Deliver to'),for(final a in user['addresses'])ActionChip(label:Text(a['street'],overflow:TextOverflow.ellipsis),onPressed:(){street.text=a['street'];pin.text=a['pin'];}),
 field(name,'Name'),field(street,'House, street, landmark, city'),field(pin,'PIN code',numeric:true),
 TextButton(onPressed:busy?null:()=>run(()async{
 final addresses=[{'street':street.text.trim(),'pin':pin.text.trim()},...user['addresses'].where((a)=>a['street']!=street.text.trim())];
 user=await api.request('me',{'addresses':addresses,'name':name.text.trim()},'PUT');
 }),child:const Text('Save address'))]);
 Widget bag(){
 final sum=cart.values.fold<int>(0,(s,p)=>s+(p['price'] as int)*(p['qty'] as int));
 final fee=store['fee']??0;
 return ListView(children:[title('Shopping bag'),if(cart.isEmpty)const Text('Choose a product to get started.'),
 for(final p in cart.values)Card(color:Colors.white,child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
 Text("${p['name']} · ${p['variant']}"),Row(children:[Text(money(p['price']*p['qty'])),const Spacer(),IconButton(onPressed:()=>quantity(p,p['qty']-1),icon:const Icon(Icons.remove)),Text("${p['qty']}"),IconButton(onPressed:()=>quantity(p,p['qty']+1),icon:const Icon(Icons.add))])]))),
 if(cart.isNotEmpty)...[Text('Products ${money(sum)}   ·   Delivery ${money(fee)}'),
 if(user.isEmpty)button('Sign in to checkout',()async{tab=3;})else ...[
 address(),field(note,'Delivery instructions (optional)'),Text("Pay ${money(sum+fee)} in cash when your order arrives."),
 button('Place COD order',()async{
 if(key.isEmpty)key='${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1<<30)}';
 final result=await api.request('orders',{'key':key,'fee':fee,'address':{'name':name.text,'street':street.text,'pin':pin.text,'note':note.text,'phone':user['phone']},
 'items':cart.values.map((p)=>{'sku':p['_id'],'qty':p['qty'],'price':p['price']}).toList()});
 cart.clear();key='';orders=[result];tab=2;note.clear();await track();await load();
 })]]]);
 }
 Future<void> track()async{
 final token=api.token;
 try{final rows=await api.request('orders');if(mounted&&token==api.token)setState((){orders=List<RowData>.from(rows);issue='';});}
 catch(e){if(mounted)setState(()=>issue=message(e));}
 }
 Widget history()=>RefreshIndicator(onRefresh:track,child:ListView(physics:const AlwaysScrollableScrollPhysics(),children:[title('Your orders'),if(orders.isEmpty)const Text('No recent orders.'),
 for(final o in orders)Card(color:Colors.white,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(o['_id']),title(o['status']),Text("COD · ${money(o['total'])} · ${o['cash']}"),
 for(final p in o['items'])Text("${p['qty']} × ${p['name']} · ${p['variant']}"),
 const Divider(),for(final h in o['history'])Text("✓  ${h['status']}   ${DateTime.fromMillisecondsSinceEpoch(h['at']).toString().substring(0,16)}"),
 if(o['otp']!=null)...[title("Delivery code · ${o['otp']}"),const Text('Share only when receiving your items.'),button("Call ${o['driverName']}",()async{await launchUrl(Uri.parse("tel:${o['driverPhone']}"));})],
 if(o['status']=='Placed')button('Cancel order',()async{await api.request("orders/${o['_id']}",{'status':'Cancelled'});await track();})
 ])))]));
 Widget account()=>ListView(children:[title(user['name']),Text(user['phone']),address(),
 if((store['phone']??'').isNotEmpty)button('Call store',()async{await launchUrl(Uri.parse("tel:${store['phone']}"));}),
 button('Sign out',()async{try{await api.request('logout',{});}finally{api.token=null;user={};orders=[];cart.clear();key='';savedOnly=false;for(final c in [name,street,pin,note,phone,password]){c.clear();}tab=0;}})]);
 @override Widget build(BuildContext context)=>Scaffold(
 appBar:AppBar(centerTitle:true,title:const Text('COSMOS',style:TextStyle(fontFamily:'serif',letterSpacing:5,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>tab==2&&user.isNotEmpty?track():load(),icon:const Icon(Icons.refresh))]),
 body:SafeArea(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Column(children:[
 if(busy)const LinearProgressIndicator(),
 if(issue.isNotEmpty)ListTile(title:Text(issue,style:const TextStyle(color:rose)),trailing:IconButton(onPressed:()=>setState(()=>issue=''),icon:const Icon(Icons.close))),
 Expanded(child:AbsorbPointer(absorbing:busy,child:tab==0?home():tab==1?bag():user.isEmpty?login():tab==2?history():account()))]))),
 bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){if(busy)return;setState((){tab=i;issue='';});if(i==2&&user.isNotEmpty)track();},destinations:[
 const NavigationDestination(icon:Icon(Icons.storefront_outlined),label:'Shop'),
 NavigationDestination(icon:Badge(isLabelVisible:cart.isNotEmpty,label:Text('${cart.length}'),child:const Icon(Icons.shopping_bag_outlined)),label:'Bag'),
 const NavigationDestination(icon:Icon(Icons.receipt_long_outlined),label:'Orders'),
 const NavigationDestination(icon:Icon(Icons.person_outline),label:'Account')]));
}
