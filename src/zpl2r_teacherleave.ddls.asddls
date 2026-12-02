@AccessControl.authorizationCheck: #MANDATORY
@Metadata.allowExtensions: true
@EndUserText.label: 'Verlof docent'
define view entity ZPL2R_TEACHERLEAVE
  as select from zpl2teacherleave as TeacherLeave
  association to parent ZPL2R_TEACHER as _Teacher on $projection.ParentUUID = _Teacher.UUID
{
  key uuid as UUID,
  parent_uuid as ParentUUID,
  date_from as DateFrom,
  date_to as DateTo,
  description as Description,
  _Teacher
}