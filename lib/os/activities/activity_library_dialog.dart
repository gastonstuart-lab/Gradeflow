import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_library.dart';

enum ActivityLibraryTarget { wheel, mystery }
typedef ActivityLibrarySelection = ({ActivityContent content, ActivityLibraryTarget target});

class ActivityLibraryDialog extends StatefulWidget {
  const ActivityLibraryDialog({super.key,required this.library,this.initialEntries=const []});
  final ActivityLibrary library;
  final List<String> initialEntries;
  @override State<ActivityLibraryDialog> createState()=>_ActivityLibraryDialogState();
}
class _ActivityLibraryDialogState extends State<ActivityLibraryDialog> {
  late Future<void> _load=widget.library.load();
  bool _busy=false;
  String? _error;

  Future<void> _edit([ActivityContent? item]) async {
    final form=GlobalKey<FormState>();
    var title=item?.title??'';
    var source=(item?.entries??widget.initialEntries).join('\n');
    final result=await showDialog<({String title,String source})>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(item==null?'New activity set':'Edit activity set'),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Form(key:form,child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          TextFormField(initialValue:title,maxLength:60,decoration:const InputDecoration(labelText:'Set title'),
            onChanged:(v)=>title=v,validator:(v)=>v==null||v.trim().isEmpty?'Enter a title':null),
          TextFormField(initialValue:source,minLines:5,maxLines:9,
            decoration:const InputDecoration(labelText:'Entries · one per line',alignLabelWithHint:true,border:OutlineInputBorder()),
            onChanged:(v)=>source=v,validator:(v)=>ActivityContent.validate(title,ActivityContent.parse(v??''))),
          const SizedBox(height:8),
          const Text('2–24 entries, up to 80 characters each. Use lesson content, not private student information.'),
        ])))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:(){if(form.currentState!.validate()) Navigator.pop(ctx,(title:title,source:source));},child:const Text('Save set'))],
    ));
    if(!mounted||result==null)return;
    await _change(()=>widget.library.save(id:item?.id,title:result.title,source:result.source));
  }

  Future<void> _delete(ActivityContent item) async {
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Delete this saved set?'),content:Text(item.title),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete'))]));
    if(!mounted||confirmed!=true)return;
    await _change(()=>widget.library.remove(item.id));
  }

  Future<void> _change(Future<void> Function() action) async {
    setState((){_busy=true;_error=null;});
    try{await action();}
    catch(e){if(mounted)setState(()=>_error=e is FormatException?e.message.toString():'Could not save the library. Your previous saved sets are unchanged.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Activity library'),
    content:SizedBox(width:560,child:FutureBuilder<void>(future:_load,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const SizedBox(height:96,child:Center(child:CircularProgressIndicator()));
      if(snapshot.hasError)return Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Saved activities could not be loaded. No data was overwritten.'),
        TextButton(onPressed:()=>setState(()=>_load=widget.library.load()),child:const Text('Retry'))]);
      final items=widget.library.items;
      return SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('Saved on this device for this account. Use any set as a wheel or mystery challenge.'),
        const SizedBox(height:12),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(_busy)const LinearProgressIndicator(),
        FilledButton.icon(onPressed:_busy?null:()=>_edit(),icon:const Icon(Icons.add),label:const Text('New set')),
        if(items.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:18),child:Text('No saved sets yet. Add vocabulary, speaking prompts or lesson topics.')),
        for(final item in items) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[Expanded(child:Text(item.title,style:Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip:'Edit ${item.title}',onPressed:_busy?null:()=>_edit(item),icon:const Icon(Icons.edit_outlined)),
              IconButton(tooltip:'Delete ${item.title}',onPressed:_busy?null:()=>_delete(item),icon:const Icon(Icons.delete_outline))]),
            Text('${item.entries.length} entries · ${item.entries.take(3).join(' · ')}',maxLines:2,overflow:TextOverflow.ellipsis),
            const SizedBox(height:8),
            Wrap(spacing:8,runSpacing:6,children:[
              OutlinedButton(onPressed:_busy?null:()=>Navigator.pop(context,(content:item,target:ActivityLibraryTarget.wheel)),child:const Text('Use in wheel')),
              OutlinedButton(onPressed:_busy?null:()=>Navigator.pop(context,(content:item,target:ActivityLibraryTarget.mystery)),child:const Text('Use as mystery boxes')),
            ]),
          ]))),
      ]));
    })),
    actions:[TextButton(onPressed:_busy?null:()=>Navigator.pop(context),child:const Text('Done'))],
  );
}
