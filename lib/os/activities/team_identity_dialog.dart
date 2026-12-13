import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_catalog.dart';
import 'package:gradeflow/os/activities/team_identity.dart';

class TeamIdentityDialog extends StatefulWidget {
  const TeamIdentityDialog({super.key,required this.identity,required this.otherNames});
  final TeamIdentity identity;
  final List<String> otherNames;
  @override State<TeamIdentityDialog> createState()=>_TeamIdentityDialogState();
}
class _TeamIdentityDialogState extends State<TeamIdentityDialog> {
  final _form=GlobalKey<FormState>();
  late String _name=widget.identity.name;
  late int _color=widget.identity.colorIndex;
  late TeamMascot _mascot=widget.identity.mascot;
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Team identity'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Form(key:_form,child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        TextFormField(initialValue:_name,maxLength:24,decoration:const InputDecoration(labelText:'Team name'),
          onChanged:(v)=>_name=v,validator:(v){
            final name=(v??'').trim();
            if(name.isEmpty||name.length>24)return 'Enter 1–24 characters.';
            if(widget.otherNames.any((n)=>n.toLowerCase()==name.toLowerCase()))return 'Choose a unique team name.';
            return null;
          }),
        const SizedBox(height:8),
        const Text('Team colour'),
        Wrap(spacing:8,children:[
          for(var i=0;i<activityPalette.length;i++)ChoiceChip(
            label:Icon(Icons.circle,color:activityPalette[i]),selected:_color==i,
            onSelected:(_)=>setState(()=>_color=i)),
        ]),
        const SizedBox(height:12),
        const Text('Mascot'),
        Wrap(spacing:8,runSpacing:6,children:[
          for(final mascot in TeamMascot.values)ChoiceChip(
            avatar:Icon(TeamIdentity(name:'',colorIndex:_color,mascot:mascot).icon),
            label:Text(mascot.name),selected:_mascot==mascot,onSelected:(_)=>setState(()=>_mascot=mascot)),
        ]),
      ])))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:(){if(_form.currentState!.validate())Navigator.pop(context,
        TeamIdentity(name:_name.trim(),colorIndex:_color,mascot:_mascot));},child:const Text('Save team')),
    ]);
}
