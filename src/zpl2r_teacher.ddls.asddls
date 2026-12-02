@AccessControl.authorizationCheck: #MANDATORY
@Metadata.allowExtensions: true
@ObjectModel.sapObjectNodeType.name: 'ZPL2TEACHER'
@EndUserText.label: '###GENERATED Core Data Service Entity'
@ObjectModel.semanticKey: [ 'ShortName' ]
define root view entity ZPL2R_TEACHER
  as select from ZPL2TEACHER as Teacher
  composition [0..*] of ZPL2R_TEACHERLEAVE as _Leave
{
  key uuid as UUID,
  short_name as ShortName,
  full_name as FullName,
  discipline as Discipline,
  email as Email,
  is_external as IsExternal,
  is_active as IsActive,
  max_hours_per_week as MaxHoursPerWeek,
  works_monday as WorksMonday,
  works_tuesday as WorksTuesday,
  works_wednesday as WorksWednesday,
  works_thursday as WorksThursday,
  works_friday as WorksFriday,
  @Semantics.user.createdBy: true
  local_created_by as LocalCreatedBy,
  @Semantics.systemDateTime.createdAt: true
  local_created_at as LocalCreatedAt,
  @Semantics.user.localInstanceLastChangedBy: true
  local_last_changed_by as LocalLastChangedBy,
  @Semantics.systemDateTime.localInstanceLastChangedAt: true
  local_last_changed_at as LocalLastChangedAt,
  @Semantics.systemDateTime.lastChangedAt: true
  last_changed_at as LastChangedAt,
  _Leave
}
