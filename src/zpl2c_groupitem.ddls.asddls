@Metadata.allowExtensions: true
@Metadata.ignorePropagatedAnnotations: true
@EndUserText.label: 'Groepsles'
@AccessControl.authorizationCheck: #MANDATORY
define view entity ZPL2C_GROUPITEM
  as projection on ZPL2R_GROUPITEM
  association [1..1] to ZPL2R_GROUPITEM as _BaseEntity on $projection.UUID = _BaseEntity.UUID
{
  key UUID,
  ParentUUID,
  RootUUID,
  TemplateItemUUID,
  Title,
  ItemType,
  LessonDate,
  TimeFrom,
  TimeTo,
  TeacherUUID,
  RoomUUID,
  IsManual,
  IsFixed,
  _GroupBlock : redirected to parent ZPL2C_GROUPBLOCK,
  _Group : redirected to ZPL2C_GROUP,
  _BaseEntity
}