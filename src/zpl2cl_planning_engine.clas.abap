"! <p class="shorttext synchronized">Rekent de planning van een groep uit</p>
"! Bepaalt op basis van het sjabloon de datum van elk blok en elke les.
"! Planwijze per module:
"! <ul><li>S (of leeg met duur &gt; 0): opeenvolgend; modules in dezelfde track na elkaar</li>
"! <li>V (of leeg met duur 0): vaste dag; dag-offset telt vanaf de start van de groep</li>
"! <li>O: opvulling; op de eerste lesdag waar de andere lessen maar één dagdeel vullen,
"! met eventueel een maximum per week en een maximum aantal weken tussen twee sessies</li></ul>
"! De klasse leest en schrijft niets; dat doet de aanroeper.
CLASS zpl2cl_planning_engine DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS:
      BEGIN OF gc_mode,
        sequential TYPE c LENGTH 1 VALUE 'S',
        fixed_day  TYPE c LENGTH 1 VALUE 'V',
        filler     TYPE c LENGTH 1 VALUE 'O',
      END OF gc_mode,
      gc_time_first_day TYPE t VALUE '100000',
      gc_time_other_day TYPE t VALUE '093000',
      gc_morning_end    TYPE t VALUE '123000',
      gc_afternoon_start TYPE t VALUE '130000'.

    TYPES:
      BEGIN OF ty_module,
        uuid                     TYPE sysuuid_x16,
        module_name              TYPE c LENGTH 60,
        sequence                 TYPE i,
        track                    TYPE c LENGTH 10,
        duration_days            TYPE i,
        prerequisite_module_uuid TYPE sysuuid_x16,
        plan_mode                TYPE c LENGTH 1,
        max_per_week             TYPE i,
        max_weeks_apart          TYPE i,
      END OF ty_module,
      tt_module TYPE STANDARD TABLE OF ty_module WITH EMPTY KEY,

      BEGIN OF ty_template_item,
        uuid              TYPE sysuuid_x16,
        parent_uuid       TYPE sysuuid_x16,
        title             TYPE c LENGTH 80,
        day_offset        TYPE i,
        time_from         TYPE t,
        time_to           TYPE t,
        item_type         TYPE c LENGTH 20,
        lead_teacher_uuid TYPE sysuuid_x16,
      END OF ty_template_item,
      tt_template_item TYPE STANDARD TABLE OF ty_template_item WITH EMPTY KEY,

      "! Blok dat de planner handmatig heeft vastgezet
      BEGIN OF ty_manual_block,
        module_uuid   TYPE sysuuid_x16,
        start_date    TYPE d,
        duration_days TYPE i,
      END OF ty_manual_block,
      tt_manual_block TYPE HASHED TABLE OF ty_manual_block WITH UNIQUE KEY module_uuid,

      "! Bestaande les die niet verplaatst wordt (handmatig of vastgezet)
      BEGIN OF ty_kept_item,
        template_item_uuid TYPE sysuuid_x16,
        lesson_date        TYPE d,
        time_from          TYPE t,
        time_to            TYPE t,
      END OF ty_kept_item,
      tt_kept_item TYPE STANDARD TABLE OF ty_kept_item WITH EMPTY KEY,

      BEGIN OF ty_block_plan,
        module_uuid   TYPE sysuuid_x16,
        sequence      TYPE i,
        start_date    TYPE d,
        duration_days TYPE i,
      END OF ty_block_plan,
      tt_block_plan TYPE STANDARD TABLE OF ty_block_plan WITH EMPTY KEY,

      BEGIN OF ty_item_plan,
        template_item_uuid TYPE sysuuid_x16,
        module_uuid        TYPE sysuuid_x16,
        title              TYPE c LENGTH 80,
        item_type          TYPE c LENGTH 20,
        lesson_date        TYPE d,
        time_from          TYPE t,
        time_to            TYPE t,
        teacher_uuid       TYPE sysuuid_x16,
      END OF ty_item_plan,
      tt_item_plan TYPE STANDARD TABLE OF ty_item_plan WITH EMPTY KEY.

    METHODS constructor
      IMPORTING io_calendar TYPE REF TO zpl2cl_planning_calendar.

    "! Rekent de planning uit.
    "! @parameter ev_unplaced | Aantal opvulonderdelen zonder vrije halve dag
    METHODS plan
      IMPORTING iv_start_date     TYPE d
                it_modules        TYPE tt_module
                it_items          TYPE tt_template_item
                it_manual_blocks  TYPE tt_manual_block OPTIONAL
                it_kept_items     TYPE tt_kept_item OPTIONAL
      EXPORTING et_blocks         TYPE tt_block_plan
                et_items          TYPE tt_item_plan
                ev_unplaced       TYPE i.

    "! Effectieve planwijze van een module.
    CLASS-METHODS get_mode
      IMPORTING is_module      TYPE ty_module
      RETURNING VALUE(rv_mode) TYPE ty_module-plan_mode.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_day,
        day       TYPE d,
        morning   TYPE abap_bool,
        afternoon TYPE abap_bool,
      END OF ty_day,
      tt_day TYPE HASHED TABLE OF ty_day WITH UNIQUE KEY day,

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

    DATA mo_calendar    TYPE REF TO zpl2cl_planning_calendar.
    DATA mv_group_start TYPE d.
    DATA mv_offset_base TYPE i.
    DATA mt_days        TYPE tt_day.

    METHODS get_halves
      IMPORTING iv_time_from TYPE t
                iv_time_to   TYPE t
      EXPORTING ev_morning   TYPE abap_bool
                ev_afternoon TYPE abap_bool.

    METHODS mark_busy
      IMPORTING iv_date      TYPE d
                iv_time_from TYPE t
                iv_time_to   TYPE t.

    METHODS lesson_times
      IMPORTING iv_date      TYPE d
                is_item      TYPE ty_template_item
      EXPORTING ev_time_from TYPE t
                ev_time_to   TYPE t.

    METHODS week_index
      IMPORTING iv_date         TYPE d
      RETURNING VALUE(rv_index) TYPE i.

    METHODS week_end
      IMPORTING iv_week        TYPE i
      RETURNING VALUE(rv_date) TYPE d.

    METHODS count_workdays
      IMPORTING iv_from         TYPE d
                iv_to           TYPE d
      RETURNING VALUE(rv_count) TYPE i.

    METHODS day_from_start
      IMPORTING iv_offset      TYPE i
      RETURNING VALUE(rv_date) TYPE d.

    METHODS add_item
      IMPORTING is_item   TYPE ty_template_item
                iv_date   TYPE d
                iv_from   TYPE t
                iv_to     TYPE t
      CHANGING  ct_items  TYPE tt_item_plan.

    METHODS block_from_items
      IMPORTING is_module       TYPE ty_module
                it_items        TYPE tt_item_plan
      RETURNING VALUE(rs_block) TYPE ty_block_plan.
ENDCLASS.



CLASS zpl2cl_planning_engine IMPLEMENTATION.

  METHOD constructor.
    mo_calendar = io_calendar.
  ENDMETHOD.


  METHOD get_mode.
    rv_mode = to_upper( is_module-plan_mode ).
    IF rv_mode IS INITIAL.
      rv_mode = COND #( WHEN is_module-duration_days <= 0 THEN gc_mode-fixed_day ELSE gc_mode-sequential ).
    ENDIF.
  ENDMETHOD.


  METHOD plan.
    CLEAR: et_blocks, et_items, ev_unplaced, mt_days.

    mv_group_start = mo_calendar->next_workday( iv_start_date ).

    " Dag-offset: begint het sjabloon bij 0 of bij 1?
    mv_offset_base = 1.
    LOOP AT it_items TRANSPORTING NO FIELDS WHERE day_offset <= 0.
      mv_offset_base = 0.
      EXIT.
    ENDLOOP.

    DATA(lt_modules) = it_modules.
    SORT lt_modules BY sequence.

    " Bestaande vaste lessen bezetten hun dagdelen al
    LOOP AT it_kept_items INTO DATA(ls_kept).
      mark_busy( iv_date = ls_kept-lesson_date iv_time_from = ls_kept-time_from iv_time_to = ls_kept-time_to ).
    ENDLOOP.

    " ---- 1. Opeenvolgende modules ----
    DATA lt_track_end  TYPE tt_track_end.
    DATA lt_module_end TYPE tt_module_end.
    DATA(lv_all_next) = mv_group_start.

    LOOP AT lt_modules INTO DATA(ls_module).
      IF get_mode( ls_module ) <> gc_mode-sequential.
        CONTINUE.
      ENDIF.
      DATA(lv_duration) = COND i( WHEN ls_module-duration_days > 0 THEN ls_module-duration_days ELSE 1 ).

      " Vroegste start: na de vorige module in dezelfde track (zonder track: na alle tracks)
      DATA(lv_start) = mv_group_start.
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
      lv_start = mo_calendar->next_workday( lv_start ).

      " Handmatig blok houdt zijn eigen datum en duur
      READ TABLE it_manual_blocks INTO DATA(ls_manual) WITH TABLE KEY module_uuid = ls_module-uuid.
      IF sy-subrc = 0 AND ls_manual-start_date IS NOT INITIAL.
        lv_start = ls_manual-start_date.
        IF ls_manual-duration_days > 0.
          lv_duration = ls_manual-duration_days.
        ENDIF.
      ENDIF.

      APPEND VALUE #( module_uuid   = ls_module-uuid
                      sequence      = ls_module-sequence
                      start_date    = lv_start
                      duration_days = lv_duration ) TO et_blocks.

      LOOP AT it_items INTO DATA(ls_item) WHERE parent_uuid = ls_module-uuid.
        IF line_exists( it_kept_items[ template_item_uuid = ls_item-uuid ] ).
          CONTINUE.
        ENDIF.
        DATA(lv_offset) = ls_item-day_offset - mv_offset_base.
        IF lv_offset < 0.
          lv_offset = 0.
        ENDIF.
        DATA(lv_date) = mo_calendar->add_workdays( iv_date = lv_start iv_days = lv_offset ).
        lesson_times( EXPORTING iv_date = lv_date is_item = ls_item
                      IMPORTING ev_time_from = DATA(lv_from) ev_time_to = DATA(lv_to) ).
        add_item( EXPORTING is_item = ls_item iv_date = lv_date iv_from = lv_from iv_to = lv_to
                  CHANGING  ct_items = et_items ).
      ENDLOOP.

      " Einde van het blok bijhouden voor de volgende modules
      DATA(lv_next) = mo_calendar->add_workdays( iv_date = lv_start iv_days = lv_duration ).
      INSERT VALUE #( module_uuid = ls_module-uuid next_day = lv_next ) INTO TABLE lt_module_end.
      IF ls_module-track IS INITIAL.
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
    ENDLOOP.

    " ---- 2. Vaste dagen (offset vanaf de start van de groep) ----
    LOOP AT lt_modules INTO ls_module.
      IF get_mode( ls_module ) <> gc_mode-fixed_day.
        CONTINUE.
      ENDIF.
      READ TABLE it_manual_blocks INTO ls_manual WITH TABLE KEY module_uuid = ls_module-uuid.
      IF sy-subrc = 0.
        APPEND VALUE #( module_uuid = ls_module-uuid sequence = ls_module-sequence
                        start_date = ls_manual-start_date duration_days = ls_manual-duration_days ) TO et_blocks.
        CONTINUE.
      ENDIF.
      DATA lt_module_items TYPE tt_item_plan.
      CLEAR lt_module_items.
      LOOP AT it_items INTO ls_item WHERE parent_uuid = ls_module-uuid.
        IF line_exists( it_kept_items[ template_item_uuid = ls_item-uuid ] ).
          CONTINUE.
        ENDIF.
        lv_date = day_from_start( ls_item-day_offset ).
        lesson_times( EXPORTING iv_date = lv_date is_item = ls_item
                      IMPORTING ev_time_from = lv_from ev_time_to = lv_to ).
        add_item( EXPORTING is_item = ls_item iv_date = lv_date iv_from = lv_from iv_to = lv_to
                  CHANGING  ct_items = lt_module_items ).
      ENDLOOP.
      APPEND block_from_items( is_module = ls_module it_items = lt_module_items ) TO et_blocks.
      APPEND LINES OF lt_module_items TO et_items.
    ENDLOOP.

    " Bezetting van alle geplande lessen tot nu toe
    DATA lv_last_day TYPE d.
    lv_last_day = mv_group_start.
    LOOP AT et_items INTO DATA(ls_planned).
      mark_busy( iv_date = ls_planned-lesson_date iv_time_from = ls_planned-time_from iv_time_to = ls_planned-time_to ).
      IF ls_planned-lesson_date > lv_last_day.
        lv_last_day = ls_planned-lesson_date.
      ENDIF.
    ENDLOOP.

    " ---- 3. Opvulling in vrije dagdelen ----
    " Modules met een regel per week of tussen sessies eerst, zodat zij als eerste een plek krijgen
    DATA(lt_fillers) = lt_modules.
    DATA lv_has_rule TYPE i.
    SORT lt_fillers BY sequence.
    DATA lt_fillers_sorted LIKE lt_fillers.
    DO 2 TIMES.
      lv_has_rule = sy-index.
      LOOP AT lt_fillers INTO ls_module.
        IF ( lv_has_rule = 1 AND ( ls_module-max_per_week > 0 OR ls_module-max_weeks_apart > 0 ) )
        OR ( lv_has_rule = 2 AND ls_module-max_per_week <= 0 AND ls_module-max_weeks_apart <= 0 ).
          APPEND ls_module TO lt_fillers_sorted.
        ENDIF.
      ENDLOOP.
    ENDDO.

    LOOP AT lt_fillers_sorted INTO ls_module.
      IF get_mode( ls_module ) <> gc_mode-filler.
        CONTINUE.
      ENDIF.
      READ TABLE it_manual_blocks INTO ls_manual WITH TABLE KEY module_uuid = ls_module-uuid.
      IF sy-subrc = 0.
        APPEND VALUE #( module_uuid = ls_module-uuid sequence = ls_module-sequence
                        start_date = ls_manual-start_date duration_days = ls_manual-duration_days ) TO et_blocks.
        CONTINUE.
      ENDIF.

      DATA lt_filler_items TYPE tt_template_item.
      lt_filler_items = VALUE #( FOR ls_fi IN it_items WHERE ( parent_uuid = ls_module-uuid ) ( ls_fi ) ).
      SORT lt_filler_items BY day_offset time_from.

      CLEAR lt_module_items.
      DATA(lv_previous) = mv_group_start.
      DATA(lv_has_previous) = abap_false.
      LOOP AT lt_filler_items INTO ls_item.
        IF line_exists( it_kept_items[ template_item_uuid = ls_item-uuid ] ).
          CONTINUE.
        ENDIF.
        get_halves( EXPORTING iv_time_from = ls_item-time_from iv_time_to = ls_item-time_to
                    IMPORTING ev_morning = DATA(lv_need_morning) ev_afternoon = DATA(lv_need_afternoon) ).

        DATA(lv_earliest) = day_from_start( ls_item-day_offset ).
        " Niet meer dan x weken na de vorige sessie: dan eerder beginnen dan het sjabloon zegt
        DATA lv_latest TYPE d.
        CLEAR lv_latest.
        IF ls_module-max_weeks_apart > 0 AND lv_has_previous = abap_true.
          DATA(lv_last_week) = week_index( lv_previous ) + ls_module-max_weeks_apart.
          lv_latest = week_end( lv_last_week ).
          IF lv_earliest > lv_latest.
            lv_earliest = lv_previous + 1.
          ENDIF.
        ENDIF.
        IF lv_previous > lv_earliest.
          lv_earliest = lv_previous.
        ENDIF.

        " Eerst zoeken naar een kantoordag met een vrij dagdeel, daarna naar elke vrije plek
        DATA lv_found TYPE d.
        CLEAR lv_found.
        " Ronde 1: kantoordag binnen het venster, ronde 2: elke vrije plek binnen het venster,
        " ronde 3: elke vrije plek binnen het traject, ook als de weekregel dan niet klopt,
        " ronde 4: elke vrije plek daarna (ronde 3 en 4 worden gemeld als niet goed ingepland)
        " Zonder tijd (zelfstudie, individueel) telt een onderdeel niet mee voor de regels
        DATA(lv_timed) = xsdbool( lv_need_morning = abap_true OR lv_need_afternoon = abap_true ).
        IF lv_timed = abap_false.
          CLEAR lv_latest.
        ENDIF.
        DO 4 TIMES.
          DATA(lv_pass) = sy-index.
          DATA lv_limit TYPE d.
          lv_limit = lv_last_day.
          IF lv_latest IS NOT INITIAL AND lv_latest < lv_limit AND lv_pass < 3.
            lv_limit = lv_latest.
          ENDIF.
          IF lv_pass = 4.
            lv_limit = lv_last_day + 120.
          ENDIF.
          lv_date = mo_calendar->next_workday( lv_earliest ).
          WHILE lv_date <= lv_limit.
            READ TABLE mt_days INTO DATA(ls_day) WITH TABLE KEY day = lv_date.
            IF sy-subrc <> 0.
              CLEAR ls_day.
            ENDIF.
            DATA(lv_free) = xsdbool( NOT ( lv_need_morning = abap_true AND ls_day-morning = abap_true )
                                     AND NOT ( lv_need_afternoon = abap_true AND ls_day-afternoon = abap_true ) ).
            " Kantoordag: het andere dagdeel heeft al lessen (alleen bij een halve dag)
            DATA(lv_office) = xsdbool( ( lv_need_morning = abap_true AND lv_need_afternoon = abap_true )
                                       OR ( lv_need_morning = abap_false AND lv_need_afternoon = abap_false )
                                       OR ls_day-morning = abap_true OR ls_day-afternoon = abap_true ).
            DATA(lv_week_ok) = abap_true.
            IF ls_module-max_per_week > 0 AND lv_timed = abap_true AND lv_pass <> 3.
              DATA(lv_week) = week_index( lv_date ).
              DATA(lv_in_week) = 0.
              LOOP AT lt_module_items INTO ls_planned WHERE time_from IS NOT INITIAL.
                IF week_index( ls_planned-lesson_date ) = lv_week.
                  lv_in_week += 1.
                ENDIF.
              ENDLOOP.
              IF lv_in_week >= ls_module-max_per_week.
                lv_week_ok = abap_false.
              ENDIF.
            ENDIF.
            IF lv_free = abap_true AND lv_week_ok = abap_true AND ( lv_office = abap_true OR lv_pass > 1 ).
              lv_found = lv_date.
              EXIT.
            ENDIF.
            lv_date = lv_date + 1.
            lv_date = mo_calendar->next_workday( lv_date ).
          ENDWHILE.
          IF lv_found IS NOT INITIAL.
            EXIT.
          ENDIF.
        ENDDO.

        IF lv_found IS INITIAL OR lv_pass >= 3.
          ev_unplaced += 1.
        ENDIF.
        IF lv_found IS INITIAL.
          lv_found = mo_calendar->next_workday( lv_earliest ).
        ENDIF.

        mark_busy( iv_date = lv_found iv_time_from = ls_item-time_from iv_time_to = ls_item-time_to ).
        add_item( EXPORTING is_item = ls_item iv_date = lv_found iv_from = ls_item-time_from iv_to = ls_item-time_to
                  CHANGING  ct_items = lt_module_items ).
        IF lv_timed = abap_true.
          lv_previous = lv_found.
          lv_has_previous = abap_true.
        ENDIF.
      ENDLOOP.

      APPEND block_from_items( is_module = ls_module it_items = lt_module_items ) TO et_blocks.
      APPEND LINES OF lt_module_items TO et_items.
    ENDLOOP.
  ENDMETHOD.


  METHOD get_halves.
    ev_morning = abap_false.
    ev_afternoon = abap_false.
    IF iv_time_from IS INITIAL.
      RETURN.      " geen tijd: zelfstudie of individueel, geen kantoordagdeel
    ENDIF.
    IF iv_time_from < gc_morning_end.
      ev_morning = abap_true.
    ENDIF.
    IF iv_time_to > gc_afternoon_start OR ( iv_time_to IS INITIAL AND iv_time_from >= gc_afternoon_start ).
      ev_afternoon = abap_true.
    ENDIF.
  ENDMETHOD.


  METHOD mark_busy.
    get_halves( EXPORTING iv_time_from = iv_time_from iv_time_to = iv_time_to
                IMPORTING ev_morning = DATA(lv_morning) ev_afternoon = DATA(lv_afternoon) ).
    IF lv_morning = abap_false AND lv_afternoon = abap_false.
      RETURN.
    ENDIF.
    READ TABLE mt_days ASSIGNING FIELD-SYMBOL(<ls_day>) WITH TABLE KEY day = iv_date.
    IF sy-subrc <> 0.
      INSERT VALUE #( day = iv_date ) INTO TABLE mt_days ASSIGNING <ls_day>.
    ENDIF.
    IF lv_morning = abap_true.
      <ls_day>-morning = abap_true.
    ENDIF.
    IF lv_afternoon = abap_true.
      <ls_day>-afternoon = abap_true.
    ENDIF.
  ENDMETHOD.


  METHOD lesson_times.
    " Dag 1 van de groep start om 10:00; zonder tijd in het sjabloon geldt 9:30
    ev_time_from = is_item-time_from.
    ev_time_to = is_item-time_to.
    IF ev_time_from IS INITIAL.
      " Zelfstudie of individueel onderdeel zonder tijd: zo laten
      RETURN.
    ENDIF.
    IF iv_date = mv_group_start AND ev_time_from < gc_time_first_day.
      ev_time_from = gc_time_first_day.
      IF ev_time_to IS NOT INITIAL AND ev_time_to <= ev_time_from.
        CLEAR ev_time_to.
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD week_index.
    DATA lv_monday TYPE d.
    DATA lv_diff TYPE i.
    DATA(lv_weekday) = zpl2cl_planning_calendar=>get_weekday( mv_group_start ).
    lv_monday = mv_group_start - lv_weekday + 1.
    lv_diff = iv_date - lv_monday.
    rv_index = lv_diff DIV 7.
  ENDMETHOD.


  METHOD week_end.
    " Vrijdag van week iv_week (week 0 = de week waarin de groep start)
    DATA lv_monday TYPE d.
    DATA(lv_weekday) = zpl2cl_planning_calendar=>get_weekday( mv_group_start ).
    lv_monday = mv_group_start - lv_weekday + 1.
    rv_date = lv_monday + iv_week * 7 + 4.
  ENDMETHOD.


  METHOD count_workdays.
    DATA lv_date TYPE d.
    rv_count = 0.
    lv_date = iv_from.
    WHILE lv_date <= iv_to.
      IF mo_calendar->is_workday( lv_date ) = abap_true.
        rv_count += 1.
      ENDIF.
      lv_date = lv_date + 1.
    ENDWHILE.
    IF rv_count = 0.
      rv_count = 1.
    ENDIF.
  ENDMETHOD.


  METHOD day_from_start.
    DATA(lv_offset) = iv_offset - mv_offset_base.
    IF lv_offset < 0.
      lv_offset = 0.
    ENDIF.
    rv_date = mo_calendar->add_workdays( iv_date = mv_group_start iv_days = lv_offset ).
  ENDMETHOD.


  METHOD add_item.
    APPEND VALUE #( template_item_uuid = is_item-uuid
                    module_uuid        = is_item-parent_uuid
                    title              = is_item-title
                    item_type          = is_item-item_type
                    lesson_date        = iv_date
                    time_from          = iv_from
                    time_to            = iv_to
                    teacher_uuid       = is_item-lead_teacher_uuid ) TO ct_items.
  ENDMETHOD.


  METHOD block_from_items.
    rs_block-module_uuid = is_module-uuid.
    rs_block-sequence = is_module-sequence.
    IF it_items IS INITIAL.
      rs_block-start_date = mv_group_start.
      rs_block-duration_days = COND #( WHEN is_module-duration_days > 0 THEN is_module-duration_days ELSE 1 ).
      RETURN.
    ENDIF.
    DATA(lv_first) = it_items[ 1 ]-lesson_date.
    DATA(lv_last) = lv_first.
    LOOP AT it_items INTO DATA(ls_item).
      IF ls_item-lesson_date < lv_first.
        lv_first = ls_item-lesson_date.
      ENDIF.
      IF ls_item-lesson_date > lv_last.
        lv_last = ls_item-lesson_date.
      ENDIF.
    ENDLOOP.
    rs_block-start_date = lv_first.
    rs_block-duration_days = count_workdays( iv_from = lv_first iv_to = lv_last ).
  ENDMETHOD.

ENDCLASS.
