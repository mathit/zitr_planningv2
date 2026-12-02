"! <p class="shorttext synchronized">Werkdagkalender voor de planning</p>
"! Rekent met lesdagen: alleen maandag t/m vrijdag, feestdagen uit
"! ZPL2HOLIDAY worden overgeslagen.
CLASS zpl2cl_planning_calendar DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES tt_dates TYPE SORTED TABLE OF d WITH UNIQUE KEY table_line.

    "! Kalender met de feestdagen uit tabel ZPL2HOLIDAY.
    CLASS-METHODS create_from_db
      RETURNING VALUE(ro_calendar) TYPE REF TO zpl2cl_planning_calendar.

    METHODS constructor
      IMPORTING it_holidays TYPE tt_dates OPTIONAL.

    "! Dag van de week: 1 = maandag ... 7 = zondag.
    CLASS-METHODS get_weekday
      IMPORTING iv_date           TYPE d
      RETURNING VALUE(rv_weekday) TYPE i.

    "! Werkdag = maandag t/m vrijdag en geen feestdag.
    METHODS is_workday
      IMPORTING iv_date           TYPE d
      RETURNING VALUE(rv_workday) TYPE abap_bool.

    "! Eerste werkdag op of na de opgegeven datum.
    METHODS next_workday
      IMPORTING iv_date        TYPE d
      RETURNING VALUE(rv_date) TYPE d.

    "! Schuift iv_days werkdagen op vanaf de eerste werkdag op of na
    "! iv_date. iv_days = 0 geeft die eerste werkdag zelf.
    METHODS add_workdays
      IMPORTING iv_date        TYPE d
                iv_days        TYPE i
      RETURNING VALUE(rv_date) TYPE d.

  PRIVATE SECTION.
    DATA mt_holidays TYPE tt_dates.
ENDCLASS.



CLASS zpl2cl_planning_calendar IMPLEMENTATION.

  METHOD create_from_db.
    DATA lt_dates TYPE STANDARD TABLE OF d WITH EMPTY KEY.
    DATA lt_holidays TYPE tt_dates.
    SELECT holiday_date FROM zpl2holiday INTO TABLE @lt_dates.
    LOOP AT lt_dates INTO DATA(lv_date).
      INSERT lv_date INTO TABLE lt_holidays.
    ENDLOOP.
    ro_calendar = NEW #( lt_holidays ).
  ENDMETHOD.

  METHOD constructor.
    mt_holidays = it_holidays.
  ENDMETHOD.

  METHOD get_weekday.
    " 01-01-1900 was een maandag
    DATA lv_base TYPE d VALUE '19000101'.
    DATA lv_diff TYPE i.
    lv_diff = iv_date - lv_base.
    rv_weekday = lv_diff MOD 7 + 1.
  ENDMETHOD.

  METHOD is_workday.
    rv_workday = abap_false.
    IF get_weekday( iv_date ) > 5.
      RETURN.
    ENDIF.
    IF line_exists( mt_holidays[ table_line = iv_date ] ).
      RETURN.
    ENDIF.
    rv_workday = abap_true.
  ENDMETHOD.

  METHOD next_workday.
    rv_date = iv_date.
    WHILE is_workday( rv_date ) = abap_false.
      rv_date = rv_date + 1.
    ENDWHILE.
  ENDMETHOD.

  METHOD add_workdays.
    DATA lv_next TYPE d.
    rv_date = next_workday( iv_date ).
    DO iv_days TIMES.
      lv_next = rv_date + 1.
      rv_date = next_workday( lv_next ).
    ENDDO.
  ENDMETHOD.

ENDCLASS.
