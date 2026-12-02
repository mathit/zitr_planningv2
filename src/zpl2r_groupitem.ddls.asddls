@AccessControl.authorizationCheck: #MANDATORY
@Metadata.allowExtensions: true
@EndUserText.label: 'Groepsles'
define view entity ZPL2R_GROUPITEM
  as select from zpl2groupitem as GroupItem
  association to parent ZPL2R_GROUPBLOCK as _GroupBlock on $projection.ParentUUID = _GroupBlock.UUID
  association [1..1] to ZPL2R_GROUP as _Group on $projection.RootUUID = _Group.UUID
{
  key uuid as UUID,
  parent_uuid as ParentUUID,
  root_uuid as RootUUID,
  template_item_uuid as TemplateItemUUID,
  title as Title,
  item_type as ItemType,
  lesson_date as LessonDate,
  time_from as TimeFrom,
  time_to as TimeTo,
  teacher_uuid as TeacherUUID,
  room_uuid as RoomUUID,
  is_manual as IsManual,
  is_fixed as IsFixed,
  _GroupBlock,
  _Group
}