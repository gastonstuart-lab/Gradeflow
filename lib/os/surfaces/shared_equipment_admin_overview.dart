import 'package:flutter/material.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

/// Read-only overview of the shared, school-scoped pilot.
class SharedEquipmentAdminOverview extends StatefulWidget {
  const SharedEquipmentAdminOverview({super.key,required this.gateway,required this.initialDate});
  final IsolatedEquipmentBookingAdapter gateway;
  final String initialDate;
  @override
  State<SharedEquipmentAdminOverview> createState()=>_SharedEquipmentAdminOverviewState();
}

class _SharedEquipmentAdminOverviewState extends State<SharedEquipmentAdminOverview> {
  late String date=widget.initialDate;
  SharedAdminDay? snapshot;
  bool loading=false;
  String? error;
  @override
  void initState(){super.initState();refresh();}

  Future<void> refresh() async {
    if(loading)return;
    setState((){loading=true;error=null;snapshot=null;});
    try {
      final next=await widget.gateway.loadAdminDay(date);
      if(mounted)setState(()=>snapshot=next);
    } on SharedEquipmentFailure catch(e){
      if(mounted)setState(()=>error=e.message);
    } finally {
      if(mounted)setState(()=>loading=false);
    }
  }

  String time(DateTime value)=>'${value.toUtc().toIso8601String().substring(0,16).replaceFirst('T',' ')} UTC';

  @override
  Widget build(BuildContext context){
    final current=snapshot;
    return Scaffold(appBar:AppBar(title:const Text('Equipment overview')),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(icon:const Icon(Icons.calendar_today),label:Text(date),
            onPressed:loading?null:()async{
              final selected=await showDatePicker(context:context,initialDate:DateTime.parse(date),
                firstDate:DateTime(2000),lastDate:DateTime(2100));
              if(!mounted||selected==null)return;
              setState(()=>date=selected.toIso8601String().substring(0,10));
              await refresh();
            }),
          OutlinedButton.icon(onPressed:loading?null:refresh,icon:const Icon(Icons.refresh),
            label:const Text('Refresh overview')),
        ]),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)Text(error!),
        if(current!=null)...[
          Text(current.bookingOpen?'Bookings open':'Bookings closed'),
          Text('School day: ${current.schoolToday} · ${current.timeZone}'),
          const SizedBox(height:12),
          Wrap(spacing:8,runSpacing:8,children:[
            Chip(label:Text('${current.bookings.where((b)=>b.booking.status=="reserved").length} reserved')),
            Chip(label:Text('${current.outstanding.length} in custody')),
            Chip(label:Text('${current.outstanding.where((h)=>h.overdue).length} overdue')),
          ]),
          const SizedBox(height:16),
          Text('Outstanding equipment · all dates',style:Theme.of(context).textTheme.titleLarge),
          if(current.outstanding.isEmpty)const Text('No outstanding equipment'),
          for(final h in current.outstanding)
            Card(child:ListTile(leading:Icon(h.overdue?Icons.warning_amber:Icons.inventory_2_outlined),
              title:Text('${h.deviceId} · ${h.overdue?"Overdue":"In custody"}'),
              subtitle:Text('Teacher: ${h.teacherId}\nClass: ${h.classId} · ${h.date}\nDue: ${time(h.dueAt)}'))),
          const SizedBox(height:16),
          Text('Booking calendar · 8 periods',style:Theme.of(context).textTheme.titleLarge),
          for(final slot in current.slots)
            Card(child:ExpansionTile(title:Text('Period ${slot.period}'),
              subtitle:Text(current.categories.map((c)=>'${c.label}: ${slot.remaining.forType(c.id)} available').join(' · ')),
              children:[
                if(!current.bookings.any((b)=>b.booking.periods.contains(slot.period)))const ListTile(title:Text('No bookings')),
                for(final b in current.bookings.where((b)=>b.booking.periods.contains(slot.period)))
                  ListTile(title:Text('${b.teacherId} · ${b.booking.classId}'),
                    subtitle:Text('${b.booking.status} · ${current.categories.where((c)=>b.booking.quantities.forType(c.id)>0).map((c)=>'${b.booking.quantities.forType(c.id)} ${c.label}').join(', ')}')),
              ])),
        ],
      ]));
  }
}
