CLASS ltcl_engine DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS:
      gc_start TYPE d VALUE '20270104',   " maandag
      gc_sap   TYPE sysuuid_x16 VALUE '00000000000000000000000000000001',
      gc_fix   TYPE sysuuid_x16 VALUE '00000000000000000000000000000002',
      gc_fill  TYPE sysuuid_x16 VALUE '00000000000000000000000000000003'.

    DATA mo_cut TYPE REF TO zpl2cl_planning_engine.

    METHODS setup.
    METHODS fixed_day_counts_from_start FOR TESTING.
    METHODS filler_uses_free_afternoon FOR TESTING.
    METHODS filler_skips_busy_morning FOR TESTING.
    METHODS filler_max_per_week FOR TESTING.
    METHODS filler_max_weeks_apart FOR TESTING.
    METHODS untimed_item_not_counted FOR TESTING.
    METHODS first_day_starts_at_ten FOR TESTING.

    METHODS sap_module
      RETURNING VALUE(rs_module) TYPE zpl2cl_planning_engine=>ty_module.
    METHODS item
      IMPORTING iv_uuid        TYPE sysuuid_x16
                iv_parent      TYPE sysuuid_x16
                iv_offset      TYPE i
                iv_from        TYPE t
                iv_to          TYPE t
      RETURNING VALUE(rs_item) TYPE zpl2cl_planning_engine=>ty_template_item.
    METHODS date_of
      IMPORTING it_items       TYPE zpl2cl_planning_engine=>tt_item_plan
                iv_uuid        TYPE sysuuid_x16
      RETURNING VALUE(rv_date) TYPE d.
ENDCLASS.


CLASS ltcl_engine IMPLEMENTATION.

  METHOD setup.
    mo_cut = NEW #( NEW zpl2cl_planning_calendar( ) ).
  ENDMETHOD.

  METHOD sap_module.
    rs_module = VALUE #( uuid = gc_sap module_name = 'SAP' sequence = 10 track = 'SAP' duration_days = 5 ).
  ENDMETHOD.

  METHOD item.
    rs_item = VALUE #( uuid = iv_uuid parent_uuid = iv_parent day_offset = iv_offset
                       time_from = iv_from time_to = iv_to title = 'Les' item_type = 'Les' ).
  ENDMETHOD.

  METHOD date_of.
    rv_date = it_items[ template_item_uuid = iv_uuid ]-lesson_date.
  ENDMETHOD.

  METHOD fixed_day_counts_from_start.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( uuid = gc_fix module_name = 'Matching' sequence = 920 track = 'FIXED' duration_days = 0 ) ).
    lt_items = VALUE #( ( item( iv_uuid = 'A0000000000000000000000000000001' iv_parent = gc_fix iv_offset = 6
                                iv_from = '093000' iv_to = '123000' ) ) ).
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ).
    " dag 6 = maandag in week 2
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'A0000000000000000000000000000001' )
                                        exp = CONV d( '20270111' ) ).
  ENDMETHOD.

  METHOD filler_uses_free_afternoon.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( sap_module( ) )
                          ( uuid = gc_fill module_name = 'Workshop' sequence = 500 track = 'WORKSHOP'
                            duration_days = 1 plan_mode = 'O' ) ).
    lt_items = VALUE #( ( item( iv_uuid = 'B0000000000000000000000000000001' iv_parent = gc_sap iv_offset = 1
                                iv_from = '100000' iv_to = '163000' ) )
                        ( item( iv_uuid = 'B0000000000000000000000000000002' iv_parent = gc_sap iv_offset = 2
                                iv_from = '093000' iv_to = '123000' ) )
                        ( item( iv_uuid = 'C0000000000000000000000000000001' iv_parent = gc_fill iv_offset = 1
                                iv_from = '130000' iv_to = '163000' ) ) ).
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ev_unplaced = DATA(lv_unplaced) ).
    " dag 1 is vol, dag 2 heeft alleen een ochtend: de workshop komt op dinsdagmiddag
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000001' )
                                        exp = CONV d( '20270105' ) ).
    cl_abap_unit_assert=>assert_equals( act = lv_unplaced exp = 0 ).
  ENDMETHOD.

  METHOD filler_skips_busy_morning.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( sap_module( ) )
                          ( uuid = gc_fill module_name = 'Workshop' sequence = 500 track = 'WORKSHOP'
                            duration_days = 1 plan_mode = 'O' ) ).
    lt_items = VALUE #( ( item( iv_uuid = 'B0000000000000000000000000000001' iv_parent = gc_sap iv_offset = 1
                                iv_from = '100000' iv_to = '120000' ) )
                        ( item( iv_uuid = 'B0000000000000000000000000000002' iv_parent = gc_sap iv_offset = 2
                                iv_from = '133000' iv_to = '163000' ) )
                        ( item( iv_uuid = 'C0000000000000000000000000000001' iv_parent = gc_fill iv_offset = 1
                                iv_from = '093000' iv_to = '120000' ) ) ).
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ).
    " ochtend-workshop: maandagochtend is bezet, dinsdag alleen middag bezet
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000001' )
                                        exp = CONV d( '20270105' ) ).
  ENDMETHOD.

  METHOD filler_max_per_week.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( uuid = gc_sap module_name = 'SAP' sequence = 10 track = 'SAP' duration_days = 10 )
                          ( uuid = gc_fill module_name = 'Soft skills' sequence = 910 track = 'FIXED'
                            duration_days = 0 plan_mode = 'O' max_per_week = 1 ) ).
    DO 10 TIMES.
      APPEND item( iv_uuid = CONV #( |B00000000000000000000000000000{ sy-index WIDTH = 2 ALIGN = RIGHT PAD = '0' }| )
                   iv_parent = gc_sap iv_offset = sy-index iv_from = '093000' iv_to = '123000' ) TO lt_items.
    ENDDO.
    APPEND item( iv_uuid = 'C0000000000000000000000000000001' iv_parent = gc_fill iv_offset = 1
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    APPEND item( iv_uuid = 'C0000000000000000000000000000002' iv_parent = gc_fill iv_offset = 2
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ).
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000001' )
                                        exp = CONV d( '20270104' ) ).
    " tweede sessie mag pas in de volgende week
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000002' )
                                        exp = CONV d( '20270111' ) ).
  ENDMETHOD.

  METHOD filler_max_weeks_apart.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( uuid = gc_sap module_name = 'SAP' sequence = 10 track = 'SAP' duration_days = 20 )
                          ( uuid = gc_fill module_name = 'Soft skills' sequence = 910 track = 'FIXED'
                            duration_days = 0 plan_mode = 'O' max_per_week = 1 max_weeks_apart = 2 ) ).
    DO 20 TIMES.
      APPEND item( iv_uuid = CONV #( |B00000000000000000000000000000{ sy-index WIDTH = 2 ALIGN = RIGHT PAD = '0' }| )
                   iv_parent = gc_sap iv_offset = sy-index iv_from = '093000' iv_to = '123000' ) TO lt_items.
    ENDDO.
    APPEND item( iv_uuid = 'C0000000000000000000000000000001' iv_parent = gc_fill iv_offset = 1
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    " sjabloon zegt dag 20 (week 4), maar dat is meer dan 2 weken na de eerste sessie
    APPEND item( iv_uuid = 'C0000000000000000000000000000002' iv_parent = gc_fill iv_offset = 20
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ).
    " eerste vrije week na de eerste sessie
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000002' )
                                        exp = CONV d( '20270111' ) ).
  ENDMETHOD.

  METHOD untimed_item_not_counted.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( uuid = gc_sap module_name = 'SAP' sequence = 10 track = 'SAP' duration_days = 10 )
                          ( uuid = gc_fill module_name = 'Soft skills' sequence = 910 track = 'FIXED'
                            duration_days = 0 plan_mode = 'O' max_per_week = 1 ) ).
    DO 10 TIMES.
      APPEND item( iv_uuid = CONV #( |B00000000000000000000000000000{ sy-index WIDTH = 2 ALIGN = RIGHT PAD = '0' }| )
                   iv_parent = gc_sap iv_offset = sy-index iv_from = '093000' iv_to = '123000' ) TO lt_items.
    ENDDO.
    APPEND item( iv_uuid = 'C0000000000000000000000000000001' iv_parent = gc_fill iv_offset = 1
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    " individueel gesprek zonder tijd in week 2
    APPEND item( iv_uuid = 'C0000000000000000000000000000009' iv_parent = gc_fill iv_offset = 6
                 iv_from = '000000' iv_to = '000000' ) TO lt_items.
    APPEND item( iv_uuid = 'C0000000000000000000000000000002' iv_parent = gc_fill iv_offset = 6
                 iv_from = '130000' iv_to = '160000' ) TO lt_items.
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ev_unplaced = DATA(lv_unplaced) ).
    " het gesprek zonder tijd telt niet mee voor het maximum per week
    cl_abap_unit_assert=>assert_equals( act = date_of( it_items = lt_plan iv_uuid = 'C0000000000000000000000000000002' )
                                        exp = CONV d( '20270111' ) ).
    cl_abap_unit_assert=>assert_equals( act = lv_unplaced exp = 0 ).
  ENDMETHOD.

  METHOD first_day_starts_at_ten.
    DATA lt_modules TYPE zpl2cl_planning_engine=>tt_module.
    DATA lt_items TYPE zpl2cl_planning_engine=>tt_template_item.
    lt_modules = VALUE #( ( sap_module( ) ) ).
    lt_items = VALUE #( ( item( iv_uuid = 'B0000000000000000000000000000001' iv_parent = gc_sap iv_offset = 1
                                iv_from = '093000' iv_to = '123000' ) ) ).
    mo_cut->plan( EXPORTING iv_start_date = gc_start it_modules = lt_modules it_items = lt_items
                  IMPORTING et_items = DATA(lt_plan) ).
    cl_abap_unit_assert=>assert_equals( act = lt_plan[ 1 ]-time_from exp = CONV t( '100000' ) ).
  ENDMETHOD.

ENDCLASS.
