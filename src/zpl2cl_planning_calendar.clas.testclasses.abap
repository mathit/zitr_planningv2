CLASS ltcl_calendar DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA mo_cut TYPE REF TO zpl2cl_planning_calendar.

    METHODS setup.
    METHODS weekday_monday FOR TESTING.
    METHODS weekend_is_no_workday FOR TESTING.
    METHODS holiday_is_no_workday FOR TESTING.
    METHODS next_workday_skips_weekend FOR TESTING.
    METHODS add_workdays_skips_holiday FOR TESTING.
    METHODS add_zero_days_on_saturday FOR TESTING.
ENDCLASS.


CLASS ltcl_calendar IMPLEMENTATION.

  METHOD setup.
    " 25-12-2026 (vrijdag) is een feestdag
    mo_cut = NEW #( VALUE #( ( CONV d( '20261225' ) ) ) ).
  ENDMETHOD.

  METHOD weekday_monday.
    cl_abap_unit_assert=>assert_equals( act = zpl2cl_planning_calendar=>get_weekday( CONV d( '20261130' ) ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = zpl2cl_planning_calendar=>get_weekday( CONV d( '20261206' ) ) exp = 7 ).
  ENDMETHOD.

  METHOD weekend_is_no_workday.
    cl_abap_unit_assert=>assert_false( mo_cut->is_workday( CONV d( '20261205' ) ) ).
    cl_abap_unit_assert=>assert_true( mo_cut->is_workday( CONV d( '20261204' ) ) ).
  ENDMETHOD.

  METHOD holiday_is_no_workday.
    cl_abap_unit_assert=>assert_false( mo_cut->is_workday( CONV d( '20261225' ) ) ).
  ENDMETHOD.

  METHOD next_workday_skips_weekend.
    cl_abap_unit_assert=>assert_equals( act = mo_cut->next_workday( CONV d( '20261205' ) ) exp = CONV d( '20261207' ) ).
  ENDMETHOD.

  METHOD add_workdays_skips_holiday.
    " do 24-12 + 1 werkdag: vrijdag 25-12 is feestdag, dus maandag 28-12
    cl_abap_unit_assert=>assert_equals( act = mo_cut->add_workdays( iv_date = CONV d( '20261224' ) iv_days = 1 )
                                        exp = CONV d( '20261228' ) ).
  ENDMETHOD.

  METHOD add_zero_days_on_saturday.
    cl_abap_unit_assert=>assert_equals( act = mo_cut->add_workdays( iv_date = CONV d( '20261205' ) iv_days = 0 )
                                        exp = CONV d( '20261207' ) ).
  ENDMETHOD.

ENDCLASS.
