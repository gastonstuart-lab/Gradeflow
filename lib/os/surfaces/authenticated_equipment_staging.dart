import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:gradeflow/services/authenticated_equipment_gateway.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'shared_equipment_pilot.dart';

/// The staging view uses the normal signed-in account. Auth changes discard
/// all screen state, including cached bookings and pending operation closures.
class AuthenticatedEquipmentStaging extends StatelessWidget {
  const AuthenticatedEquipmentStaging({super.key,required this.date,required this.period,
    this.initialClassId});
  final String? date,initialClassId;
  final int period;
  @override
  Widget build(BuildContext context) {
    if(!AuthenticatedEquipmentGateway.available) {
      return const Center(child:Text('Equipment staging is unavailable.'));
    }
    return StreamBuilder<User?>(stream:FirebaseAuth.instance.authStateChanges(),
      builder:(context,snapshot){
        final user=snapshot.data;
        if(user==null) return Center(child:Text(snapshot.connectionState==ConnectionState.waiting
          ? 'Checking signed-in account…' : 'Sign in to open Equipment Centre.'));
        return _EquipmentSessionView(key:ValueKey(user.uid),uid:user.uid,
          date:date,period:period,initialClassId:initialClassId);
      });
  }
}

class _EquipmentSessionView extends StatefulWidget {
  const _EquipmentSessionView({super.key,required this.uid,required this.date,
    required this.period,this.initialClassId});
  final String uid;
  final String? date,initialClassId;
  final int period;
  @override
  State<_EquipmentSessionView> createState()=>_EquipmentSessionViewState();
}
class _EquipmentSessionViewState extends State<_EquipmentSessionView> {
  late Future<EquipmentStagingSession> session=AuthenticatedEquipmentGateway(widget.uid).open();
  bool? adminMode;
  @override
  Widget build(BuildContext context)=>FutureBuilder<EquipmentStagingSession>(future:session,
    builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      final value=snapshot.data;
      if(value==null||snapshot.hasError) return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(snapshot.error is SharedEquipmentFailure
          ? (snapshot.error as SharedEquipmentFailure).message
          : 'Equipment staging is unavailable for this account.'),
        TextButton(onPressed:()=>setState((){
          session=AuthenticatedEquipmentGateway(widget.uid).open();adminMode=null;
        }),child:const Text('Check access again')),
      ]));
      final selected=adminMode??(!value.teacher);
      return Column(children:[
        if(value.teacher&&value.administrator)
          SegmentedButton<bool>(segments:const [
            ButtonSegment(value:false,label:Text('Teacher booking')),
            ButtonSegment(value:true,label:Text('Administrator')),
          ],selected:{selected},onSelectionChanged:(choice)=>setState(()=>adminMode=choice.single)),
        Expanded(child:SharedEquipmentPilot(key:ValueKey(selected),
          date:widget.date??value.schoolToday,period:widget.period,initialClassId:widget.initialClassId,
          authenticatedGateway:value.gateway,authenticatedAdministrator:selected)),
      ]);
    });
}
