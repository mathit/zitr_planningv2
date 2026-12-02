CLASS lhc_zpl2r_group DEFINITION INHERITING FROM cl_abap_behavior_handler.
  PRIVATE SECTION.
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
    " De datums rekent ZPL2CL_PLANNING_ENGINE uit; hier worden alleen
    " blokken en lessen aangemaakt, bijgewerkt of verwijderd.
    DATA lt_block_create TYPE TABLE FOR CREATE zpl2r_group\_GroupBlock.
    DATA lt_block_update TYPE TABLE FOR UPDATE zpl2r_group\\GroupBlock.
    DATA lt_item_create  TYPE TABLE FOR CREATE zpl2r_group\\GroupBlock\_GroupItem.
    DATA lt_item_update  TYPE TABLE FOR UPDATE zpl2r_group\\GroupItem.
    DATA lt_item_delete  TYPE TABLE FOR DELETE zpl2r_group\\GroupItem.

    DATA(lo_calendar) = zpl2cl_planning_calendar=>create_from_db( ).
    DATA(lo_engine) = NEW zpl2cl_planning_engine( lo_calendar ).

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
                                 text     = |Vul eerst sjabloon en startdatum in.| ) )
          TO reported-traineegroup.
        CONTINUE.
      ENDIF.

      " ---- Sjabloon lezen ----
      DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
      SELECT uuid, module_name, sequence, track, duration_days, prerequisite_module_uuid,
             plan_mode, max_per_week, max_weeks_apart
        FROM zpl2tmpltmdle000
        WHERE parent_uuid = @ls_group-TemplateUUID
        INTO CORRESPONDING FIELDS OF TABLE @lt_modules.

      IF lt_modules IS INITIAL.
        APPEND VALUE #( %tky = ls_group-%tky ) TO failed-traineegroup.
        APPEND VALUE #( %tky = ls_group-%tky
                        %msg = new_message_with_text(
                                 severity = if_abap_behv_message=>severity-error
                                 text     = |Het sjabloon heeft geen modules.| ) )
          TO reported-traineegroup.
        CONTINUE.
      ENDIF.

      DATA lt_template_items TYPE zpl2cl_planning_engine=>tt_template_item.
      SELECT uuid, parent_uuid, title, day_offset, time_from, time_to, item_type, lead_teacher_uuid
        FROM zpl2tmpltitem000
        WHERE root_uuid = @ls_group-TemplateUUID
        INTO CORRESPONDING FIELDS OF TABLE @lt_template_items.

      " ---- Bestaande blokken en lessen van deze groep ----
      DATA lt_group_blocks LIKE lt_all_blocks.
      lt_group_blocks = VALUE #( FOR ls_b IN lt_all_blocks
                                 WHERE ( ParentUUID = ls_group-UUID AND %is_draft = ls_group-%is_draft ) ( ls_b ) ).
      DATA lt_group_items LIKE lt_all_items.
      CLEAR lt_group_items.
      LOOP AT lt_all_items INTO DATA(ls_any_item) WHERE %is_draft = ls_group-%is_draft.
        IF line_exists( lt_group_blocks[ UUID = ls_any_item-ParentUUID ] ).
          APPEND ls_any_item TO lt_group_items.
        ENDIF.
      ENDLOOP.

      " Handmatige blokken, aangepaste volgorde en lessen die blijven staan
      DATA lt_manual TYPE zpl2cl_planning_engine=>tt_manual_block.
      DATA lt_kept TYPE zpl2cl_planning_engine=>tt_kept_item.
      CLEAR: lt_manual, lt_kept.
      LOOP AT lt_modules ASSIGNING FIELD-SYMBOL(<ls_module>).
        READ TABLE lt_group_blocks INTO DATA(ls_existing) WITH KEY TemplateModuleUUID = <ls_module>-uuid.
        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.
        IF ls_existing-Sequence IS NOT INITIAL.
          <ls_module>-sequence = ls_existing-Sequence.
        ENDIF.
        IF ls_existing-IsManual = abap_true.
          INSERT VALUE #( module_uuid   = <ls_module>-uuid
                          start_date    = ls_existing-StartDate
                          duration_days = ls_existing-DurationDays ) INTO TABLE lt_manual.
        ENDIF.
      ENDLOOP.

      LOOP AT lt_group_items INTO DATA(ls_gi).
        DATA(lv_keep) = xsdbool( ls_gi-IsManual = abap_true OR ls_gi-IsFixed = abap_true ).
        " Lessen in een handmatig blok met vaste dag of opvulling blijven ook staan
        READ TABLE lt_group_blocks INTO DATA(ls_gi_block) WITH KEY UUID = ls_gi-ParentUUID.
        IF sy-subrc = 0 AND line_exists( lt_manual[ module_uuid = ls_gi_block-TemplateModuleUUID ] ).
          READ TABLE lt_modules INTO DATA(ls_gi_module) WITH KEY uuid = ls_gi_block-TemplateModuleUUID.
          IF sy-subrc = 0 AND zpl2cl_planning_engine=>get_mode( ls_gi_module ) <> zpl2cl_planning_engine=>gc_mode-sequential.
            lv_keep = abap_true.
          ENDIF.
        ENDIF.
        IF lv_keep = abap_true.
          lv_kept_items += 1.
          APPEND VALUE #( template_item_uuid = ls_gi-TemplateItemUUID
                          lesson_date        = ls_gi-LessonDate
                          time_from          = ls_gi-TimeFrom
                          time_to            = ls_gi-TimeTo ) TO lt_kept.
        ENDIF.
      ENDLOOP.

      " ---- Planning uitrekenen ----
      lo_engine->plan( EXPORTING iv_start_date    = ls_group-StartDate
                                 it_modules       = lt_modules
                                 it_items         = lt_template_items
                                 it_manual_blocks = lt_manual
                                 it_kept_items    = lt_kept
                       IMPORTING et_blocks        = DATA(lt_block_plan)
                                 et_items         = DATA(lt_item_plan)
                                 ev_unplaced      = DATA(lv_unplaced) ).

      " ---- Blokken aanmaken of bijwerken ----
      LOOP AT lt_block_plan INTO DATA(ls_bp).
        READ TABLE lt_modules INTO DATA(ls_module) WITH KEY uuid = ls_bp-module_uuid.
        DATA ls_block LIKE LINE OF lt_group_blocks.
        CLEAR ls_block.
        READ TABLE lt_group_blocks INTO ls_block WITH KEY TemplateModuleUUID = ls_bp-module_uuid.
        DATA(lv_block_exists) = xsdbool( sy-subrc = 0 ).
        DATA(lv_block_cid) = ||.

        IF lv_block_exists = abap_true.
          IF ls_block-IsManual = abap_false.
            APPEND VALUE #( %tky         = ls_block-%tky
                            StartDate    = ls_bp-start_date
                            DurationDays = ls_bp-duration_days
                            Sequence     = ls_bp-sequence
                            %control     = VALUE #( StartDate    = if_abap_behv=>mk-on
                                                    DurationDays = if_abap_behv=>mk-on
                                                    Sequence     = if_abap_behv=>mk-on ) )
              TO lt_block_update.
          ENDIF.
        ELSE.
          lv_block_cid = |B{ lines( lt_block_create ) + 1 }|.
          APPEND VALUE #( %tky    = ls_group-%tky
                          %target = VALUE #( ( %cid               = lv_block_cid
                                               %is_draft          = ls_group-%is_draft
                                               TemplateModuleUUID = ls_module-uuid
                                               BlockName          = ls_module-module_name
                                               Track              = ls_module-track
                                               Sequence           = ls_bp-sequence
                                               StartDate          = ls_bp-start_date
                                               DurationDays       = ls_bp-duration_days
                                               %control = VALUE #( TemplateModuleUUID = if_abap_behv=>mk-on
                                                                   BlockName          = if_abap_behv=>mk-on
                                                                   Track              = if_abap_behv=>mk-on
                                                                   Sequence           = if_abap_behv=>mk-on
                                                                   StartDate          = if_abap_behv=>mk-on
                                                                   DurationDays       = if_abap_behv=>mk-on ) ) ) )
            TO lt_block_create.
          lv_created_blocks += 1.
        ENDIF.

        " ---- Lessen van dit blok ----
        DATA lt_block_items LIKE lt_all_items.
        CLEAR lt_block_items.
        IF lv_block_exists = abap_true.
          lt_block_items = VALUE #( FOR ls_bi IN lt_group_items WHERE ( ParentUUID = ls_block-UUID ) ( ls_bi ) ).
        ENDIF.

        LOOP AT lt_item_plan INTO DATA(ls_ip) WHERE module_uuid = ls_bp-module_uuid.
          READ TABLE lt_block_items INTO DATA(ls_item) WITH KEY TemplateItemUUID = ls_ip-template_item_uuid.
          IF sy-subrc = 0.
            APPEND VALUE #( %tky        = ls_item-%tky
                            Title       = ls_ip-title
                            ItemType    = ls_ip-item_type
                            LessonDate  = ls_ip-lesson_date
                            TimeFrom    = ls_ip-time_from
                            TimeTo      = ls_ip-time_to
                            TeacherUUID = ls_ip-teacher_uuid
                            %control    = VALUE #( Title       = if_abap_behv=>mk-on
                                                   ItemType    = if_abap_behv=>mk-on
                                                   LessonDate  = if_abap_behv=>mk-on
                                                   TimeFrom    = if_abap_behv=>mk-on
                                                   TimeTo      = if_abap_behv=>mk-on
                                                   TeacherUUID = if_abap_behv=>mk-on ) )
              TO lt_item_update.
            lv_updated_items += 1.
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
                                             TemplateItemUUID = ls_ip-template_item_uuid
                                             Title            = ls_ip-title
                                             ItemType         = ls_ip-item_type
                                             LessonDate       = ls_ip-lesson_date
                                             TimeFrom         = ls_ip-time_from
                                             TimeTo           = ls_ip-time_to
                                             TeacherUUID      = ls_ip-teacher_uuid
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
      ENDLOOP.

      " Gegenereerde lessen die niet meer in de planning voorkomen (onderdeel verwijderd uit het sjabloon)
      LOOP AT lt_group_items INTO ls_gi WHERE TemplateItemUUID IS NOT INITIAL.
        IF line_exists( lt_kept[ template_item_uuid = ls_gi-TemplateItemUUID ] )
           OR line_exists( lt_item_plan[ template_item_uuid = ls_gi-TemplateItemUUID ] ).
          CONTINUE.
        ENDIF.
        IF ls_gi-IsManual = abap_true OR ls_gi-IsFixed = abap_true.
          CONTINUE.
        ENDIF.
        APPEND VALUE #( %tky = ls_gi-%tky ) TO lt_item_delete.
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
      IF lv_unplaced > 0.
        APPEND VALUE #( %tky = ls_group-%tky
                        %msg = new_message_with_text(
                                 severity = if_abap_behv_message=>severity-warning
                                 text     = |{ lv_unplaced } opvullessen zonder vrije halve dag| ) )
          TO reported-traineegroup.
      ENDIF.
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
