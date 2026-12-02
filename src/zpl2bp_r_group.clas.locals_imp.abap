CLASS lhc_zpl2r_group DEFINITION INHERITING FROM cl_abap_behavior_handler.
  PRIVATE SECTION.
    CONSTANTS:
      gc_time_first_day TYPE t VALUE '100000',
      gc_time_other_day TYPE t VALUE '093000'.

    TYPES:
      BEGIN OF ty_module,
        uuid                     TYPE sysuuid_x16,
        module_name              TYPE c LENGTH 60,
        sequence                 TYPE i,
        track                    TYPE c LENGTH 10,
        duration_days            TYPE i,
        prerequisite_module_uuid TYPE sysuuid_x16,
      END OF ty_module,
      tt_module TYPE STANDARD TABLE OF ty_module WITH EMPTY KEY,

      BEGIN OF ty_track_end,
        track    TYPE c LENGTH 10,
        next_day TYPE d,
      END OF ty_track_end,
      tt_track_end TYPE HASHED TABLE OF ty_track_end WITH UNIQUE KEY track,

      BEGIN OF ty_module_end,
        module_uuid TYPE sysuuid_x16,
        next_day    TYPE d,
      END OF ty_module_end,
      tt_module_end TYPE HASHED TABLE OF ty_module_end WITH UNIQUE KEY module_uuid.

    METHODS get_global_authorizations FOR GLOBAL AUTHORIZATION
      IMPORTING REQUEST requested_authorizations FOR TraineeGroup
      RESULT result.

    METHODS generateplanning FOR MODIFY
      IMPORTING keys FOR ACTION TraineeGroup~generatePlanning
      RESULT result.
ENDCLASS.


CLASS lhc_zpl2r_group IMPLEMENTATION.

  METHOD get_global_authorizations.
  ENDMETHOD.

  METHOD generateplanning.
    DATA lt_block_create TYPE TABLE FOR CREATE zpl2r_group\_GroupBlock.
    DATA lt_block_update TYPE TABLE FOR UPDATE zpl2r_group\\GroupBlock.
    DATA lt_item_create  TYPE TABLE FOR CREATE zpl2r_group\\GroupBlock\_GroupItem.
    DATA lt_item_update  TYPE TABLE FOR UPDATE zpl2r_group\\GroupItem.
    DATA lt_item_delete  TYPE TABLE FOR DELETE zpl2r_group\\GroupItem.

    DATA(lo_calendar) = zpl2cl_planning_calendar=>create_from_db( ).

    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY TraineeGroup
        FIELDS ( GroupNumber TemplateUUID StartDate ) WITH CORRESPONDING #( keys )
      RESULT DATA(lt_groups).

    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY TraineeGroup BY \_GroupBlock
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(lt_all_blocks).

    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY GroupBlock BY \_GroupItem
        ALL FIELDS WITH CORRESPONDING #( lt_all_blocks )
      RESULT DATA(lt_all_items).

    LOOP AT lt_groups INTO DATA(ls_group).
      DATA(lv_created_blocks) = 0.
      DATA(lv_created_items) = 0.
      DATA(lv_updated_items) = 0.
      DATA(lv_kept_items) = 0.

      IF ls_group-TemplateUUID IS INITIAL OR ls_group-StartDate IS INITIAL.
        APPEND VALUE #( %tky = ls_group-%tky ) TO failed-traineegroup.
        APPEND VALUE #( %tky = ls_group-%tky
                        %msg = new_message_with_text(
                                 severity = if_abap_behv_message=>severity-error
                                 text     = |Vul eerst het sjabloon en de startdatum van groep { ls_group-GroupNumber } in.| ) )
          TO reported-traineegroup.
        CONTINUE.
      ENDIF.

      " ---- Sjabloon lezen (alleen actieve gegevens) ----
      DATA lt_modules TYPE tt_module.
      SELECT uuid, module_name, sequence, track, duration_days, prerequisite_module_uuid
        FROM zpl2tmpltmdle000
        WHERE parent_uuid = @ls_group-TemplateUUID
        INTO CORRESPONDING FIELDS OF TABLE @lt_modules.

      IF lt_modules IS INITIAL.
        APPEND VALUE #( %tky = ls_group-%tky ) TO failed-traineegroup.
        APPEND VALUE #( %tky = ls_group-%tky
                        %msg = new_message_with_text(
                                 severity = if_abap_behv_message=>severity-error
                                 text     = |Het sjabloon van groep { ls_group-GroupNumber } heeft geen modules.| ) )
          TO reported-traineegroup.
        CONTINUE.
      ENDIF.

      SELECT uuid, parent_uuid, title, day_offset, time_from, time_to, item_type, lead_teacher_uuid
        FROM zpl2tmpltitem000
        WHERE root_uuid = @ls_group-TemplateUUID
        INTO TABLE @DATA(lt_template_items).

      " Dag-offset: begint het sjabloon bij 0 of bij 1?
      DATA(lv_offset_base) = 1.
      LOOP AT lt_template_items TRANSPORTING NO FIELDS WHERE day_offset <= 0.
        lv_offset_base = 0.
        EXIT.
      ENDLOOP.

      " Bestaande blokken en lessen van deze groep
      DATA lt_group_blocks LIKE lt_all_blocks.
      lt_group_blocks = VALUE #( FOR ls_b IN lt_all_blocks WHERE ( ParentUUID = ls_group-UUID AND %is_draft = ls_group-%is_draft ) ( ls_b ) ).

      " Volgorde: een bestaand blok houdt de volgorde die de planner heeft gekozen
      LOOP AT lt_modules ASSIGNING FIELD-SYMBOL(<ls_module>).
        READ TABLE lt_group_blocks INTO DATA(ls_existing) WITH KEY TemplateModuleUUID = <ls_module>-uuid.
        IF sy-subrc = 0 AND ls_existing-Sequence IS NOT INITIAL.
          <ls_module>-sequence = ls_existing-Sequence.
        ENDIF.
      ENDLOOP.
      SORT lt_modules BY sequence.

      " ---- Blokken plannen ----
      DATA lt_track_end  TYPE tt_track_end.
      DATA lt_module_end TYPE tt_module_end.
      CLEAR: lt_track_end, lt_module_end.
      DATA(lv_group_start) = lo_calendar->next_workday( ls_group-StartDate ).
      DATA(lv_all_next) = lv_group_start.     " eerste vrije dag voor de hele groep

      LOOP AT lt_modules INTO DATA(ls_module).
        DATA(lv_duration) = COND i( WHEN ls_module-duration_days > 0 THEN ls_module-duration_days ELSE 1 ).

        " Vroegste start: na de vorige module in dezelfde track (zonder track: na alle tracks)
        DATA(lv_start) = lv_group_start.
        IF ls_module-track IS INITIAL.
          lv_start = lv_all_next.
        ELSE.
          READ TABLE lt_track_end INTO DATA(ls_track_end) WITH TABLE KEY track = ls_module-track.
          IF sy-subrc = 0.
            lv_start = ls_track_end-next_day.
          ELSE.
            READ TABLE lt_track_end INTO ls_track_end WITH TABLE KEY track = space.
            IF sy-subrc = 0.
              lv_start = ls_track_end-next_day.
            ENDIF.
          ENDIF.
        ENDIF.
        IF ls_module-prerequisite_module_uuid IS NOT INITIAL.
          READ TABLE lt_module_end INTO DATA(ls_prereq_end) WITH TABLE KEY module_uuid = ls_module-prerequisite_module_uuid.
          IF sy-subrc = 0 AND ls_prereq_end-next_day > lv_start.
            lv_start = ls_prereq_end-next_day.
          ENDIF.
        ENDIF.
        lv_start = lo_calendar->next_workday( lv_start ).

        " Bestaand blok? Een handmatig blok houdt zijn eigen datum en duur.
        DATA(lv_block_cid) = ||.
        DATA ls_block LIKE LINE OF lt_group_blocks.
        CLEAR ls_block.
        READ TABLE lt_group_blocks INTO ls_block WITH KEY TemplateModuleUUID = ls_module-uuid.
        DATA(lv_block_exists) = xsdbool( sy-subrc = 0 ).

        IF lv_block_exists = abap_true AND ls_block-IsManual = abap_true AND ls_block-StartDate IS NOT INITIAL.
          lv_start = ls_block-StartDate.
          lv_duration = COND i( WHEN ls_block-DurationDays > 0 THEN ls_block-DurationDays ELSE lv_duration ).
        ELSEIF lv_block_exists = abap_true.
          APPEND VALUE #( %tky         = ls_block-%tky
                          StartDate    = lv_start
                          DurationDays = lv_duration
                          Sequence     = ls_module-sequence
                          %control     = VALUE #( StartDate    = if_abap_behv=>mk-on
                                                  DurationDays = if_abap_behv=>mk-on
                                                  Sequence     = if_abap_behv=>mk-on ) )
            TO lt_block_update.
        ELSE.
          lv_block_cid = |B{ lines( lt_block_create ) + 1 }|.
          APPEND VALUE #( %tky    = ls_group-%tky
                          %target = VALUE #( ( %cid               = lv_block_cid
                                               %is_draft          = ls_group-%is_draft
                                               TemplateModuleUUID = ls_module-uuid
                                               BlockName          = ls_module-module_name
                                               Track              = ls_module-track
                                               Sequence           = ls_module-sequence
                                               StartDate          = lv_start
                                               DurationDays       = lv_duration
                                               %control = VALUE #( TemplateModuleUUID = if_abap_behv=>mk-on
                                                                   BlockName          = if_abap_behv=>mk-on
                                                                   Track              = if_abap_behv=>mk-on
                                                                   Sequence           = if_abap_behv=>mk-on
                                                                   StartDate          = if_abap_behv=>mk-on
                                                                   DurationDays       = if_abap_behv=>mk-on ) ) ) )
            TO lt_block_create.
          lv_created_blocks += 1.
        ENDIF.

        " Einde van het blok bijhouden voor de volgende modules
        DATA(lv_next) = lo_calendar->add_workdays( iv_date = lv_start iv_days = lv_duration ).
        INSERT VALUE #( module_uuid = ls_module-uuid next_day = lv_next ) INTO TABLE lt_module_end.
        IF ls_module-track IS INITIAL.
          " Gezamenlijke module: alle tracks gaan daarna verder
          LOOP AT lt_track_end ASSIGNING FIELD-SYMBOL(<ls_track>).
            IF <ls_track>-next_day < lv_next.
              <ls_track>-next_day = lv_next.
            ENDIF.
          ENDLOOP.
        ENDIF.
        READ TABLE lt_track_end ASSIGNING <ls_track> WITH TABLE KEY track = ls_module-track.
        IF sy-subrc = 0.
          IF <ls_track>-next_day < lv_next.
            <ls_track>-next_day = lv_next.
          ENDIF.
        ELSE.
          INSERT VALUE #( track = ls_module-track next_day = lv_next ) INTO TABLE lt_track_end.
        ENDIF.
        IF lv_next > lv_all_next.
          lv_all_next = lv_next.
        ENDIF.

        " ---- Lessen van dit blok ----
        DATA lt_block_items LIKE lt_all_items.
        CLEAR lt_block_items.
        IF lv_block_exists = abap_true.
          lt_block_items = VALUE #( FOR ls_i IN lt_all_items WHERE ( ParentUUID = ls_block-UUID AND %is_draft = ls_block-%is_draft ) ( ls_i ) ).
        ENDIF.

        LOOP AT lt_template_items INTO DATA(ls_titem) WHERE parent_uuid = ls_module-uuid.
          DATA(lv_offset) = ls_titem-day_offset - lv_offset_base.
          IF lv_offset < 0.
            lv_offset = 0.
          ENDIF.
          DATA(lv_date) = lo_calendar->add_workdays( iv_date = lv_start iv_days = lv_offset ).

          " Lestijden: dag 1 van de groep start om 10:00, andere dagen om 9:30
          DATA(lv_time_from) = ls_titem-time_from.
          DATA(lv_time_to) = ls_titem-time_to.
          IF lv_date = lv_group_start.
            IF lv_time_from IS INITIAL OR lv_time_from < gc_time_first_day.
              lv_time_from = gc_time_first_day.
            ENDIF.
          ELSEIF lv_time_from IS INITIAL.
            lv_time_from = gc_time_other_day.
          ENDIF.
          IF lv_time_to IS NOT INITIAL AND lv_time_to <= lv_time_from.
            CLEAR lv_time_to.
          ENDIF.

          READ TABLE lt_block_items INTO DATA(ls_item) WITH KEY TemplateItemUUID = ls_titem-uuid.
          IF sy-subrc = 0.
            IF ls_item-IsManual = abap_true OR ls_item-IsFixed = abap_true.
              lv_kept_items += 1.
            ELSE.
              APPEND VALUE #( %tky        = ls_item-%tky
                              Title       = ls_titem-title
                              ItemType    = ls_titem-item_type
                              LessonDate  = lv_date
                              TimeFrom    = lv_time_from
                              TimeTo      = lv_time_to
                              TeacherUUID = ls_titem-lead_teacher_uuid
                              %control    = VALUE #( Title       = if_abap_behv=>mk-on
                                                     ItemType    = if_abap_behv=>mk-on
                                                     LessonDate  = if_abap_behv=>mk-on
                                                     TimeFrom    = if_abap_behv=>mk-on
                                                     TimeTo      = if_abap_behv=>mk-on
                                                     TeacherUUID = if_abap_behv=>mk-on ) )
                TO lt_item_update.
              lv_updated_items += 1.
            ENDIF.
          ELSE.
            DATA ls_item_cba LIKE LINE OF lt_item_create.
            CLEAR ls_item_cba.
            IF lv_block_exists = abap_true.
              ls_item_cba-%tky = ls_block-%tky.
            ELSE.
              ls_item_cba-%cid_ref  = lv_block_cid.
              ls_item_cba-%is_draft = ls_group-%is_draft.
            ENDIF.
            ls_item_cba-%target = VALUE #( ( %cid             = |I{ lines( lt_item_create ) + 1 }|
                                             %is_draft        = ls_group-%is_draft
                                             RootUUID         = ls_group-UUID
                                             TemplateItemUUID = ls_titem-uuid
                                             Title            = ls_titem-title
                                             ItemType         = ls_titem-item_type
                                             LessonDate       = lv_date
                                             TimeFrom         = lv_time_from
                                             TimeTo           = lv_time_to
                                             TeacherUUID      = ls_titem-lead_teacher_uuid
                                             %control = VALUE #( RootUUID         = if_abap_behv=>mk-on
                                                                 TemplateItemUUID = if_abap_behv=>mk-on
                                                                 Title            = if_abap_behv=>mk-on
                                                                 ItemType         = if_abap_behv=>mk-on
                                                                 LessonDate       = if_abap_behv=>mk-on
                                                                 TimeFrom         = if_abap_behv=>mk-on
                                                                 TimeTo           = if_abap_behv=>mk-on
                                                                 TeacherUUID      = if_abap_behv=>mk-on ) ) ).
            APPEND ls_item_cba TO lt_item_create.
            lv_created_items += 1.
          ENDIF.
        ENDLOOP.

        " Gegenereerde lessen waarvan het onderdeel uit het sjabloon is verdwenen
        LOOP AT lt_block_items INTO ls_item
             WHERE TemplateItemUUID IS NOT INITIAL AND IsManual = abap_false AND IsFixed = abap_false.
          IF NOT line_exists( lt_template_items[ uuid = ls_item-TemplateItemUUID ] ).
            APPEND VALUE #( %tky = ls_item-%tky ) TO lt_item_delete.
          ENDIF.
        ENDLOOP.
      ENDLOOP.

      " Meldingen kort houden: een tekstmelding toont maximaal 50 tekens
      APPEND VALUE #( %tky = ls_group-%tky
                      %msg = new_message_with_text(
                               severity = if_abap_behv_message=>severity-success
                               text     = |Aangemaakt: { lv_created_blocks } blokken, { lv_created_items } lessen| ) )
        TO reported-traineegroup.
      APPEND VALUE #( %tky = ls_group-%tky
                      %msg = new_message_with_text(
                               severity = if_abap_behv_message=>severity-success
                               text     = |Bijgewerkt: { lv_updated_items } lessen| ) )
        TO reported-traineegroup.
      APPEND VALUE #( %tky = ls_group-%tky
                      %msg = new_message_with_text(
                               severity = if_abap_behv_message=>severity-success
                               text     = |Ongemoeid (handmatig/vast): { lv_kept_items } lessen| ) )
        TO reported-traineegroup.
    ENDLOOP.

    MODIFY ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY TraineeGroup
        CREATE BY \_GroupBlock FROM lt_block_create
      ENTITY GroupBlock
        UPDATE FROM lt_block_update
        CREATE BY \_GroupItem FROM lt_item_create
      ENTITY GroupItem
        UPDATE FROM lt_item_update
        DELETE FROM lt_item_delete
      MAPPED DATA(ls_mapped)
      FAILED DATA(ls_failed)
      REPORTED DATA(ls_reported).

    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY TraineeGroup
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(lt_result).

    result = VALUE #( FOR ls_res IN lt_result ( %tky = ls_res-%tky %param = ls_res ) ).
  ENDMETHOD.

ENDCLASS.


CLASS lhc_groupitem DEFINITION INHERITING FROM cl_abap_behavior_handler.
  PRIVATE SECTION.
    METHODS setrootuuid FOR DETERMINE ON MODIFY
      IMPORTING keys FOR GroupItem~setRootUUID.
ENDCLASS.


CLASS lhc_groupitem IMPLEMENTATION.

  METHOD setrootuuid.
    " Een les krijgt de groep van zijn blok als RootUUID
    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY GroupItem
        FIELDS ( ParentUUID RootUUID ) WITH CORRESPONDING #( keys )
      RESULT DATA(lt_items).

    DELETE lt_items WHERE RootUUID IS NOT INITIAL.
    CHECK lt_items IS NOT INITIAL.

    READ ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY GroupItem BY \_GroupBlock
        FIELDS ( ParentUUID ) WITH CORRESPONDING #( lt_items )
      LINK DATA(lt_links)
      RESULT DATA(lt_blocks).

    MODIFY ENTITIES OF zpl2r_group IN LOCAL MODE
      ENTITY GroupItem
        UPDATE FIELDS ( RootUUID )
        WITH VALUE #( FOR ls_link IN lt_links
                      LET ls_block = lt_blocks[ KEY id %tky = ls_link-target-%tky ] IN
                      ( %tky     = ls_link-source-%tky
                        RootUUID = ls_block-ParentUUID ) ).
  ENDMETHOD.

ENDCLASS.
