@Metadata.allowExtensions: true
@Metadata.ignorePropagatedAnnotations: true
@EndUserText.label: 'Verlof docent'
@AccessControl.authorizationCheck: #MANDATORY
define view entity ZPL2C_TEACHERLEAVE
  as projection on ZPL2R_TEACHERLEAVE
  association [1..1] to ZPL2R_TEACHERLEAVE as _BaseEntity on $projection.UUID = _BaseEntity.UUID
{
  key UUID,
  ParentUUID,
  DateFrom,
  DateTo,
  Description,
  _Teacher : redirected to parent ZPL2C_TEACHER,
  _BaseEntity
}