--------------------------------------------------------------------------------
-- Project:     Clean-Silicon Hardware-in-the-Loop Testbed (Setun-6x5 Array)
-- File:        ternary_pkg.vhd
-- Description: Базовые типы, кодировка тритов (по стандарту ЭВМ "Сетунь")
--              и функции симметричной троичной арифметики (9 и 18 тритов).
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

package ternary_pkg is

    ----------------------------------------------------------------------------
    -- 1. Кодировка трита (2 бита на 1 трит, как на перфоленте "Сетуни")
    --    "00" ->  0
    --    "01" -> +1
    --    "10" -> -1
    --    "11" -> Ошибка / Недопустимое состояние (для SymbiYosys ассертов)
    ----------------------------------------------------------------------------
    subtype trit_t is std_logic_vector(1 downto 0);

    constant TRIT_ZERO  : trit_t := "00";
    constant TRIT_POS   : trit_t := "01"; -- +1
    constant TRIT_NEG   : trit_t := "10"; -- -1 (в нотации Сетуни: 1 с тильдой)
    constant TRIT_ERR   : trit_t := "11"; -- Запрещенная комбинация

    ----------------------------------------------------------------------------
    -- 2. Разрядность слов ЭВМ "Сетунь"
    --    Короткое слово: 9 тритов (индекс 0 - младший, 8 - старший)
    --    Длинное слово: 18 тритов (индекс 0 - младший, 17 - старший)
    ----------------------------------------------------------------------------
    constant SHORT_WORD_WIDTH : integer := 9;
    constant LONG_WORD_WIDTH  : integer := 18;

    type trit_word9_t  is array (0 to SHORT_WORD_WIDTH - 1) of trit_t;
    type trit_word18_t is array (0 to LONG_WORD_WIDTH - 1)  of trit_t;

    -- Базовые константы для короткого слова (9 тритов)
    constant WORD9_ZERO : trit_word9_t := (others => TRIT_ZERO);
    constant WORD9_ONE  : trit_word9_t := (0 => TRIT_POS, others => TRIT_ZERO);
    constant WORD9_NEG1 : trit_word9_t := (0 => TRIT_NEG, others => TRIT_ZERO);

    ----------------------------------------------------------------------------
    -- 3. Девятиричные символы ввода-вывода "Сетуни" (пары тритов)
    --    W(-4), X(-3), Y(-2), Z(-1), 0, 1, 2, 3, 4
    ----------------------------------------------------------------------------
    subtype nonary_pair_t is std_logic_vector(3 downto 0); -- (старший_трит & младший_трит)

    constant NONARY_W : nonary_pair_t := TRIT_NEG  & TRIT_NEG;  -- -4 (-1, -1)
    constant NONARY_X : nonary_pair_t := TRIT_NEG  & TRIT_ZERO; -- -3 (-1,  0)
    constant NONARY_Y : nonary_pair_t := TRIT_NEG  & TRIT_POS;  -- -2 (-1, +1)
    constant NONARY_Z : nonary_pair_t := TRIT_ZERO & TRIT_NEG;  -- -1 ( 0, -1)
    constant NONARY_0 : nonary_pair_t := TRIT_ZERO & TRIT_ZERO; --  0 ( 0,  0)
    constant NONARY_1 : nonary_pair_t := TRIT_ZERO & TRIT_POS;  -- +1 ( 0, +1)
    constant NONARY_2 : nonary_pair_t := TRIT_POS  & TRIT_NEG;  -- +2 (+1, -1)
    constant NONARY_3 : nonary_pair_t := TRIT_POS  & TRIT_ZERO; -- +3 (+1,  0)
    constant NONARY_4 : nonary_pair_t := TRIT_POS  & TRIT_POS;  -- +4 (+1, +1)

    ----------------------------------------------------------------------------
    -- 4. Вспомогательные функции троичной арифметики
    ----------------------------------------------------------------------------
    -- Инверсия знака трита (смена +1 на -1 и наоборот)
    function neg_trit(a : trit_t) return trit_t;

    -- Инверсия знака 9-тритного слова
    function neg_word9(a : trit_word9_t) return trit_word9_t;

    -- Одноразрядный полный троичный сумматор: a + b + cin -> (cout, sum)
    procedure trit_full_add(
        a    : in  trit_t;
        b    : in  trit_t;
        cin  : in  trit_t;
        sum  : out trit_t;
        cout : out trit_t
    );

    -- Сложение двух 9-тритных слов (с насыщением/отбрасыванием переноса)
    function add_word9(a : trit_word9_t; b : trit_word9_t) return trit_word9_t;

    -- Инкремент (+1) 9-тритного слова
    function inc_word9(a : trit_word9_t) return trit_word9_t;

    -- Преобразование целого числа (-9841..+9841) в 9-тритное слово (для отладки/TB)
    function int_to_word9(val : integer) return trit_word9_t;

    -- Преобразование 9-тритного слова в целое число (для проверки в симуляторе)
    function word9_to_int(w : trit_word9_t) return integer;

end package ternary_pkg;

package body ternary_pkg is

    -- Перевод трита в целое число (-1, 0, 1) для внутренних таблиц
    function trit_to_small_int(t : trit_t) return integer is
    begin
        case t is
            when TRIT_POS => return 1;
            when TRIT_NEG => return -1;
            when others   => return 0;
        end case;
    end function;

    -- Перевод целого (-1, 0, 1) обратно в трит
    function small_int_to_trit(v : integer) return trit_t is
    begin
        case v is
            when  1     => return TRIT_POS;
            when -1     => return TRIT_NEG;
            when others => return TRIT_ZERO;
        end case;
    end function;

    -- Инверсия одного трита
    function neg_trit(a : trit_t) return trit_t is
    begin
        case a is
            when TRIT_POS => return TRIT_NEG;
            when TRIT_NEG => return TRIT_POS;
            when TRIT_ZERO => return TRIT_ZERO;
            when others   => return TRIT_ERR;
        end case;
    end function;

    -- Инверсия 9-тритного слова
    function neg_word9(a : trit_word9_t) return trit_word9_t is
        variable res : trit_word9_t;
    begin
        for i in 0 to SHORT_WORD_WIDTH - 1 loop
            res(i) := neg_trit(a(i));
        end loop;
        return res;
    end function;

    -- Одноразрядный троичный полный сумматор
    -- Сумма трёх тритов лежит в диапазоне [-3 .. +3]
    procedure trit_full_add(
        a    : in  trit_t;
        b    : in  trit_t;
        cin  : in  trit_t;
        sum  : out trit_t;
        cout : out trit_t
    ) is
        variable total : integer range -3 to 3;
    begin
        total := trit_to_small_int(a) + trit_to_small_int(b) + trit_to_small_int(cin);
        case total is
            when -3 => cout := TRIT_NEG;  sum := TRIT_ZERO; -- -3 = -1*3 + 0
            when -2 => cout := TRIT_NEG;  sum := TRIT_POS;  -- -2 = -1*3 + 1
            when -1 => cout := TRIT_ZERO; sum := TRIT_NEG;  -- -1 =  0*3 - 1
            when  0 => cout := TRIT_ZERO; sum := TRIT_ZERO; --  0 =  0*3 + 0
            when  1 => cout := TRIT_ZERO; sum := TRIT_POS;  -- +1 =  0*3 + 1
            when  2 => cout := TRIT_POS;  sum := TRIT_NEG;  -- +2 = +1*3 - 1
            when  3 => cout := TRIT_POS;  sum := TRIT_ZERO; -- +3 = +1*3 + 0
        end case;
    end procedure;

    -- Сложение двух 9-тритных слов
    function add_word9(a : trit_word9_t; b : trit_word9_t) return trit_word9_t is
        variable res   : trit_word9_t;
        variable carry : trit_t := TRIT_ZERO;
        variable s_bit : trit_t;
        variable c_out : trit_t;
    begin
        for i in 0 to SHORT_WORD_WIDTH - 1 loop
            trit_full_add(a(i), b(i), carry, s_bit, c_out);
            res(i) := s_bit;
            carry  := c_out;
        end loop;
        return res;
    end function;

    -- Инкремент (+1)
    function inc_word9(a : trit_word9_t) return trit_word9_t is
    begin
        return add_word9(a, WORD9_ONE);
    end function;

    -- Конвертация Integer -> 9-тритное слово (симетричное троичное представление)
    function int_to_word9(val : integer) return trit_word9_t is
        variable res : trit_word9_t := WORD9_ZERO;
        variable v   : integer := val;
        variable rem_val : integer;
    begin
        for i in 0 to SHORT_WORD_WIDTH - 1 loop
            if v = 0 then
                res(i) := TRIT_ZERO;
            else
                rem_val := v mod 3;
                -- В VHDL оператор mod может вернуть -2 или -1 для отрицательных чисел
                if rem_val = 2 or rem_val = -1 then
                    res(i) := TRIT_NEG;
                    v := (v + 1) / 3;
                elsif rem_val = 1 or rem_val = -2 then
                    res(i) := TRIT_POS;
                    v := (v - 1) / 3;
                else
                    res(i) := TRIT_ZERO;
                    v := v / 3;
                end if;
            end if;
        end loop;
        return res;
    end function;

    -- Конвертация 9-тритного слова -> Integer
    function word9_to_int(w : trit_word9_t) return integer is
        variable res    : integer := 0;
        variable weight : integer := 1;
    begin
        for i in 0 to SHORT_WORD_WIDTH - 1 loop
            res := res + trit_to_small_int(w(i)) * weight;
            weight := weight * 3;
        end loop;
        return res;
    end function;

end package body ternary_pkg;
