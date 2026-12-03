using Test, ODBC, DBInterface, Tables, Dates, DecFP, UUIDs, MariaDB_Connector_ODBC_jll, MariaDB_Connector_C_jll

include("getdata.jl")

tracefile = abspath(joinpath(@__DIR__, "odbc.log"))
ODBC.setdebug(true, tracefile)
@show ODBC.drivers()
@show ODBC.dsns()
ODBC.setdebug(false)
@test filesize(tracefile) > 0
rm(tracefile)

PLUGIN_DIR = joinpath(MariaDB_Connector_C_jll.artifact_dir, "lib", "mariadb", "plugin")
# tests run against the MariaDB Connector/ODBC jll; set ODBC_TEST_MARIADB_DRIVER to test another driver library
libpath = get(ENV, "ODBC_TEST_MARIADB_DRIVER", MariaDB_Connector_ODBC_jll.libmaodbc_path)
@show libpath
@show isfile(libpath)
ODBC.adddriver("ODBC_Test_MariaDB", libpath)
ODBC.adddsn("ODBC_Test_DSN_MariaDB", "ODBC_Test_MariaDB"; SERVER="127.0.0.1", UID="root", PLUGIN_DIR=PLUGIN_DIR, Option=67108864, CHARSET="utf8mb4")

conn = DBInterface.connect(ODBC.Connection, "ODBC_Test_DSN_MariaDB")
DBInterface.close!(conn)

# Test SecretBuffer support for secure credential handling
@testset "SecretBuffer Support" begin
    @testset "getextraauth with SecretBuffer" begin
        # Test with SecretBuffer password
        pwd = Base.SecretBuffer("secret_password")
        usr = "testuser"

        result = ODBC.getextraauth(usr, pwd, nothing)

        @test result isa Base.SecretBuffer
        @test result.size > 0

        # Read the result to verify correctness
        seekstart(result)
        result_str = String(read(result, result.size))
        @test occursin("UID={testuser}", result_str)
        @test occursin("PWD={secret_password}", result_str)
        
        # test that pwd has been shredded
        @test isempty(pwd)

        # Clean up
        Base.shred!(result)
    end

    @testset "getextraauth with all SecretBuffers" begin
        pwd = Base.SecretBuffer("secret_pwd")
        usr = Base.SecretBuffer("secret_usr")
        extra = Base.SecretBuffer("token=abc123")

        result = ODBC.getextraauth(usr, pwd, extra)

        @test result isa Base.SecretBuffer

        seekstart(result)
        result_str = String(read(result, result.size))
        @test occursin("UID={secret_usr}", result_str)
        @test occursin("PWD={secret_pwd}", result_str)
        @test occursin("token=abc123", result_str)

        # test that pwd, usr, and extra have been shredded
        @test isempty(pwd)
        @test isempty(usr)
        @test isempty(extra)

        Base.shred!(result)
    end

    @testset "getextraauth with mixed types" begin
        pwd = Base.SecretBuffer("secret")
        usr = "normaluser"

        result = ODBC.getextraauth(usr, pwd, nothing)
        @test result isa Base.SecretBuffer

        seekstart(result)
        result_str = String(read(result, result.size))
        @test occursin("UID={normaluser}", result_str)
        @test occursin("PWD={secret}", result_str)

        Base.shred!(result)
    end

    @testset "getextraauth backward compatibility" begin
        # Test that regular strings still work
        result = ODBC.getextraauth("user", "pass", nothing)

        @test result isa Base.SecretBuffer

        seekstart(result)
        result_str = String(read(result, result.size))
        @test occursin("UID={user}", result_str)
        @test occursin("PWD={pass}", result_str)

        Base.shred!(result)
    end

    @testset "getextraauth escapes closing braces" begin
        for (usr, pwd) in (("u}x", "p}w;SERVER={evil}"), (Base.SecretBuffer("u}x"), Base.SecretBuffer("p}w;SERVER={evil}")))
            result = ODBC.getextraauth(usr, pwd, nothing)
            seekstart(result)
            @test String(read(result, result.size)) == "UID={u}}x};PWD={p}}w;SERVER={evil}}}"
            Base.shred!(result)
        end
    end

    @testset "API.connect with SecretBuffer" begin
        usr = Base.SecretBuffer("root")
        pword = Base.SecretBuffer("")
        extraauth = Base.SecretBuffer("Option=67108864;CHARSET=utf8mb4")
        auth = ODBC.getextraauth(usr, pword, extraauth)
        conn = DBInterface.connect(ODBC.Connection, "Driver={ODBC_Test_MariaDB}", extraauth = auth)
        
        @test conn isa ODBC.Connection
        DBInterface.close!(conn)

        # test that the SecretBuffers have been shredded
        @test isempty(usr)
        @test isempty(pword)
        @test isempty(extraauth)
        @test isempty(auth)
    end
end

@testset "show hides connection-string credentials" begin
    for (dsn, shown) in (
            "ODBC_Test_DSN_MariaDB" => "ODBC_Test_DSN_MariaDB",
            "Driver={X Y};Server=h;UID=u;PWD=secret;Option=3" => "Driver={X Y};Server=h;UID=u;PWD=***;Option=3",
            "pwd={a;b}}c};Database=d" => "pwd=***;Database=d",
            " Password = p ;x=1" => " Password =***;x=1",
            "UID=app;ClientSecret=s;AccessToken={t;t}" => "UID=app;ClientSecret=***;AccessToken=***",
            "PWD={x}junk;A=1" => "PWD=***;A=1",
            "PWD={unterminated;A=1" => "PWD=***",
            "A=1;;PWD=z;" => "A=1;;PWD=***;",
            "Driver={a=b;PWD=c};PWD=d" => "Driver={a=b;PWD=c};PWD=***",
            "k\xff=1;pwd\xff=2" => "k\xff=1;pwd\xff=***")
        @test ODBC.redactdsn(dsn) == shown
    end
    dsn = "Driver={ODBC_Test_MariaDB};SERVER=127.0.0.1;PLUGIN_DIR=$PLUGIN_DIR;Option=67108864;CHARSET=utf8mb4;USER=root;PWD="
    conn = DBInterface.connect(ODBC.Connection, dsn)
    @test sprint(show, conn) == "ODBC.Connection($(replace(dsn, "PWD=" => "PWD=***")))"
    DBInterface.close!(conn)
end

conn = DBInterface.connect(ODBC.Connection, "Driver={ODBC_Test_MariaDB};SERVER=127.0.0.1;PLUGIN_DIR=$PLUGIN_DIR;Option=67108864;CHARSET=utf8mb4;USER=root")

DBInterface.execute(conn, "DROP DATABASE if exists mysqltest")
DBInterface.execute(conn, "CREATE DATABASE mysqltest")
DBInterface.execute(conn, "use mysqltest")

# a password containing `}` and `;` authenticates instead of ending the PWD value early
DBInterface.execute(conn, "DROP USER IF EXISTS 'odbc_brace'@'%'")
DBInterface.execute(conn, "CREATE USER 'odbc_brace'@'%' IDENTIFIED BY 'pa}ss;x={1}'")
brace_conn = DBInterface.connect(ODBC.Connection, "ODBC_Test_DSN_MariaDB"; user="odbc_brace", password="pa}ss;x={1}")
@test only(columntable(DBInterface.execute(brace_conn, "SELECT CURRENT_USER() AS u")).u) == "odbc_brace@%"
DBInterface.close!(brace_conn)
DBInterface.execute(conn, "DROP USER 'odbc_brace'@'%'")
DBInterface.execute(conn, """CREATE TABLE Employee
                 (
                     ID INT NOT NULL AUTO_INCREMENT,
                     OfficeNo TINYINT,
                     DeptNo SMALLINT,
                     EmpNo BIGINT UNSIGNED,
                     Wage FLOAT(7,2),
                     Salary DOUBLE,
                     Rate DECIMAL(5, 3),
                     LunchTime TIME,
                     JoinDate DATE,
                     LastLogin DATETIME,
                     LastLogin2 TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                     Initial CHAR(1),
                     Name VARCHAR(255) CHARACTER SET utf8mb4,
                     Photo BLOB,
                     JobType ENUM('HR', 'Management', 'Accounts'),
                     Senior BIT(1),
                     PRIMARY KEY (ID)
                 );""")

DBInterface.execute(conn, """INSERT INTO Employee (OfficeNo, DeptNo, EmpNo, Wage, Salary, Rate, LunchTime, JoinDate, LastLogin, LastLogin2, Initial, Name, Photo, JobType, Senior)
                 VALUES
                 (1, 2, 1301, 3.14, 10000.50, 1.001, '12:00:00', '2015-8-3', '2015-9-5 12:31:30', '2015-9-5 12:31:30', 'A', 'John', 'abc', 'HR', b'1'),
                 (1, 2, 1422, 3.14, 20000.25, 2.002, '13:00:00', '2015-8-4', '2015-10-12 13:12:14', '2015-10-12 13:12:14', 'B', 'Tom', 'def', 'HR', b'1'),
                 (1, 2, 1567, 3.14, 30000.00, 3.003, '12:30:00', '2015-6-2', '2015-9-5 10:05:10', '2015-9-5 10:05:10', 'C', 'Jim', 'ghi', 'Management', b'0'),
                 (1, 2, 3200, 3.14, 15000.50, 2.5, '12:30:00', '2015-7-25', '2015-10-10 12:12:25', '2015-10-10 12:12:25', 'D', '望研測来白制父委供情治当認米注。規', 'jkl', 'Accounts', b'1');
              """)

expected = (
  ID         = Union{Missing, Int32}[1, 2, 3, 4],
  OfficeNo   = Union{Missing, Int8}[1, 1, 1, 1],
  DeptNo     = Union{Missing, Int16}[2, 2, 2, 2],
  EmpNo      = Union{Missing, UInt64}[1301, 1422, 1567, 3200],
  Wage       = Union{Missing, Float32}[3.14, 3.14, 3.14, 3.14],
  Salary     = Union{Missing, Float64}[10000.5, 20000.25, 30000.0, 15000.5],
  Rate       = Union{Missing, Dec64}[d64"1.001", d64"2.002", d64"3.003", d64"2.5"],
  LunchTime  = Union{Missing, Dates.Time}[Dates.Time(12,00,00), Dates.Time(13,00,00), Dates.Time(12,30,00), Dates.Time(12,30,00)],
  JoinDate   = Union{Missing, Dates.Date}[Date("2015-08-03"), Date("2015-08-04"), Date("2015-06-02"), Date("2015-07-25")],
  LastLogin  = Union{Missing, Dates.DateTime}[DateTime("2015-09-05T12:31:30"), DateTime("2015-10-12T13:12:14"), DateTime("2015-09-05T10:05:10"), DateTime("2015-10-10T12:12:25")],
  LastLogin2 = Union{Missing, Dates.DateTime}[DateTime("2015-09-05T12:31:30"), DateTime("2015-10-12T13:12:14"), DateTime("2015-09-05T10:05:10"), DateTime("2015-10-10T12:12:25")],
  Initial    = Union{Missing, String}["A", "B", "C", "D"],
  Name       = Union{Missing, String}["John", "Tom", "Jim", "望研測来白制父委供情治当認米注。規"],
  Photo      = Union{Missing, Vector{UInt8}}[b"abc", b"def", b"ghi", b"jkl"],
  JobType    = Union{Missing, String}["HR", "HR", "Management", "Accounts"],
  Senior     = Union{Missing, Bool}[true, true, false, true],
)


# Newer MariaDB versions return NULL for division by zero instead of erroring
# Validate that the query executes successfully and returns results
result = DBInterface.execute(
    conn, "SELECT a, b, a/b AS c FROM (VALUES (2,1),(1,0),(2,1)) AS t(a,b)"
) |> columntable
@test length(result.a) == 3

cursor = DBInterface.execute(conn, "select * from Employee")
@test eltype(cursor) == ODBC.Row
@test Tables.istable(cursor)
@test Tables.rowaccess(cursor)
@test Tables.rows(cursor) === cursor
@test Tables.schema(cursor) == Tables.Schema(propertynames(expected), eltype.(collect(expected)))
@test Base.IteratorSize(typeof(cursor)) == Base.HasLength()
@test length(cursor) == 4

row = first(cursor)
@test Base.IndexStyle(typeof(row)) == Base.IndexLinear()
@test length(row) == length(expected)
@test propertynames(row) == collect(propertynames(expected))
for (i, prop) in enumerate(propertynames(row))
    @test getproperty(row, prop) == row[prop] == row[i] == expected[prop][1]
end

res = DBInterface.execute(conn, "select * from Employee") |> columntable
@test length(res) == 16
@test length(res[1]) == 4
@test res == expected

# as a prepared statement
stmt = DBInterface.prepare(conn, "select * from Employee")
cursor = DBInterface.execute(stmt)
@test eltype(cursor) == ODBC.Row
@test Tables.istable(cursor)
@test Tables.rowaccess(cursor)
@test Tables.rows(cursor) === cursor
@test Tables.schema(cursor) == Tables.Schema(propertynames(expected), eltype.(collect(expected)))
@test Base.IteratorSize(typeof(cursor)) == Base.HasLength()
@test length(cursor) == 4

row = first(cursor)
@test Base.IndexStyle(typeof(row)) == Base.IndexLinear()
@test length(row) == length(expected)
@test propertynames(row) == collect(propertynames(expected))
for (i, prop) in enumerate(propertynames(row))
    @test getproperty(row, prop) == row[prop] == row[i] == expected[prop][1]
end

res = DBInterface.execute(stmt) |> columntable
@test length(res) == 16
@test length(res[1]) == 4
@test res == expected

@test DBInterface.close!(stmt) === nothing
@test_throws ErrorException DBInterface.execute(stmt)

# insert null row
DBInterface.execute(conn, "INSERT INTO Employee () VALUES ();")
for i = 1:length(expected)
    if i == 1
        push!(expected[i], 5)
    elseif i == 11
    else
        push!(expected[i], missing)
    end
end

res = DBInterface.execute(conn, "select * from Employee") |> columntable
@test length(res) == 16
@test length(res[1]) == 5
for i = 1:length(expected)
    if i != 11
        @test isequal(res[i], expected[i])
    end
end

stmt = DBInterface.prepare(conn, "select * from Employee")
res = DBInterface.execute(stmt) |> columntable
DBInterface.close!(stmt)
@test length(res) == 16
@test length(res[1]) == 5
for i = 1:length(expected)
    if i != 11
        @test isequal(res[i], expected[i])
    end
end

# ODBC.load
# connector >= 3.1.21 reports 65535 as the VARCHAR size; the created column must still fit a utf8mb4 row (#392)
@test occursin("(255)", ODBC.sqltype(conn, String))
ODBC.load(Base.structdiff(expected, NamedTuple{(:LastLogin2, :Wage,)}), conn, "Employee_copy"; limit=4)
res = DBInterface.execute(conn, "select * from Employee_copy") |> columntable
@test length(res) == 14
@test length(res[1]) == 4
for nm in keys(res)
    @test isequal(res[nm], expected[nm][1:4])
end

# now test insert/parameter binding
DBInterface.execute(conn, "DELETE FROM Employee")
for i = 1:length(expected)
    if i != 11
        pop!(expected[i])
    end
end

stmt = DBInterface.prepare(conn,
    "INSERT INTO Employee (OfficeNo, DeptNo, EmpNo, Wage, Salary, Rate, LunchTime, JoinDate, LastLogin, LastLogin2, Initial, Name, Photo, JobType, Senior)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")

DBInterface.executemany(stmt, Base.structdiff(expected, NamedTuple{(:ID,)}))

stmt2 = DBInterface.prepare(conn, "select * from Employee")
res = DBInterface.execute(stmt2) |> columntable
DBInterface.close!(stmt2)
@test length(res) == 16
@test length(res[1]) == 4
for i = 1:length(expected)
    if i != 11 && i != 1
        @test isequal(res[i], expected[i])
    end
end

DBInterface.execute(stmt, [missing, missing, missing, missing, missing, missing, missing, missing, missing, DateTime("2015-09-05T12:31:30"), missing, missing, missing, missing, missing])
DBInterface.close!(stmt)

stmt = DBInterface.prepare(conn, "select * from Employee")
res = DBInterface.execute(stmt; ignore_driver_row_count=true) |> columntable
DBInterface.close!(stmt)
for i = 1:length(expected)
    if i != 11 && i != 1
        @test res[i][end] === missing
    end
end

DBInterface.execute(conn, """
CREATE PROCEDURE get_employee()
BEGIN
   select * from Employee;
END
""")
res = DBInterface.execute(conn, "call get_employee()") |> columntable
@test length(res) > 0
@test length(res[1]) == 5
res = DBInterface.execute(conn, "call get_employee()") |> columntable
@test length(res) > 0
@test length(res[1]) == 5
# test that we can call multiple stored procedures in a row w/o collecting results (they get cleaned up properly internally)
res = DBInterface.execute(conn, "call get_employee()")
res = DBInterface.execute(conn, "call get_employee()")

# and for prepared statements
stmt = DBInterface.prepare(conn, "call get_employee()")
res = DBInterface.execute(stmt) |> columntable
@test length(res) > 0
@test length(res[1]) == 5
res = DBInterface.execute(stmt) |> columntable
@test length(res) > 0
@test length(res[1]) == 5
res = DBInterface.execute(stmt)
res = DBInterface.execute(stmt)

results = DBInterface.executemultiple(conn, """
select ID from Employee;
select DeptNo, OfficeNo from Employee where OfficeNo IS NOT NULL
""")
state = iterate(results)
@test state !== nothing
res, st = state
@test !st
# @test_broken length(res) == 5
ret = columntable(res)
# @test_broken length(ret[1]) == 5
state = iterate(results, st)
@test state !== nothing
res, st = state
@test !st
# @test_broken length(res) == 4
ret = columntable(res)
# @test_broken length(ret[1]) == 4

DBInterface.execute(conn, """CREATE TABLE Employee2
                 (
                     ID INT NOT NULL AUTO_INCREMENT,
                     望研 VARCHAR(255) CHARACTER SET utf8mb4,
                     PRIMARY KEY (ID)
                 )""")
DBInterface.execute(conn, "INSERT INTO Employee2 (望研) VALUES ('hey'), ('ho')")
ret = DBInterface.execute(conn, "select * from Employee2") |> columntable
@test length(ret.望研) == 2

DBInterface.execute(conn, """CREATE TABLE big_decimal
                 (
                     ID INT NOT NULL AUTO_INCREMENT,
                     `dec` DECIMAL(20, 2),
                     PRIMARY KEY (ID)
                 )""")
DBInterface.execute(conn, "INSERT INTO big_decimal (`dec`) VALUES (123456789012345678.91)")
ret = DBInterface.execute(conn, "select * from big_decimal") |> columntable
@test ret.dec[1] == d128"1.2345678901234567891e17"

# a decimal with no integer digits is written with a leading 0, which the columnar buffer must hold
DBInterface.execute(conn, "CREATE TABLE decimal_width (id INT, a DECIMAL(5,5), b DECIMAL(16,16) NOT NULL, c DECIMAL(3,1))")
DBInterface.execute(conn, "INSERT INTO decimal_width VALUES (1, -0.12345, -0.1234567890123456, -99.9), (2, 0.5, 0.9999999999999999, NULL)")
@test DBInterface.execute(conn, "select a, b, c from decimal_width") isa ODBC.Cursor{true}
for kw in ((;), (iterate_rows=true,))
    local ret = DBInterface.execute(conn, "select a, b, c from decimal_width order by id"; kw...) |> columntable
    @test isequal(ret, (a=Union{Missing, Dec64}[d64"-0.12345", d64"0.5"], b=Dec64[d64"-0.1234567890123456", d64"0.9999999999999999"],
        c=Union{Missing, Dec64}[d64"-99.9", missing]))
end

ret = ODBC.tables(conn, tablename="emp%") |> columntable
@test ret.TABLE_NAME == ["Employee", "Employee2", "Employee_copy"]
ret = ODBC.columns(conn, tablename="emp%", columnname="望研") |> columntable
@test ret.COLUMN_NAME == ["望研"]

DBInterface.execute(conn, """DROP USER IF EXISTS 'authtest'""")
DBInterface.execute(conn, """CREATE USER 'authtest' IDENTIFIED BY 'authtestpw'""")

connstrconn = DBInterface.connect(ODBC.Connection, "Driver={ODBC_Test_MariaDB};SERVER=127.0.0.1;PLUGIN_DIR=$PLUGIN_DIR;Option=67108864;CHARSET=utf8mb4"; user="authtest", password="authtestpw")
@test connstrconn.dsn == "Driver={ODBC_Test_MariaDB};SERVER=127.0.0.1;PLUGIN_DIR=$PLUGIN_DIR;Option=67108864;CHARSET=utf8mb4"
ret = DBInterface.execute(connstrconn, "select current_user() as user") |> columntable
@test startswith(ret.user[1], "authtest@")
DBInterface.close!(connstrconn)

dsnconn = DBInterface.connect(ODBC.Connection, "ODBC_Test_DSN_MariaDB"; user="authtest", password="authtestpw")
@test dsnconn.dsn == "ODBC_Test_DSN_MariaDB"
# this one is more a test of odbc/mariadb behaviour that ODBC.jl itself..
# it demonstrates that the UID passed here in DSN=dsn;UID=authtest overrides the
# USER=root key in the DSN configuration.
ret = DBInterface.execute(dsnconn, "select current_user() as user") |> columntable
@test startswith(ret.user[1], "authtest@")
DBInterface.close!(dsnconn)

# #381: a cursor keeps its connection handle alive even after the Connection object becomes unreachable
cursor = DBInterface.execute(DBInterface.connect(ODBC.Connection, "ODBC_Test_DSN_MariaDB"), "select * from mysqltest.Employee"; iterate_rows=true)
GC.gc(); GC.gc()
@test length(columntable(cursor).ID) == 5

# #366: SQL_C_GUID structs are native-endian fields + 8 bytes, not the big-endian bytes of a UUID
let u = UUID("99685768-257e-462e-a29f-e6902550f030"), g = ODBC.API.SQLGUID(u)
    @test UUID(g) == u
    @test g.Data1 == 0x99685768 && g.Data2 == 0x257e && g.Data3 == 0x462e
    @test g.Data4 == (0xa2, 0x9f, 0xe6, 0x90, 0x25, 0x50, 0xf0, 0x30)
    @test ODBC.Buffer(u).buffer == Union{Missing, ODBC.API.SQLGUID}[g]
    @test sprint(show, g) == sprint(show, u)
end

# MariaDB returns invalid dates as stored (zero month or day, February 31); they raise instead of rolling over
DBInterface.execute(conn, "SET SESSION sql_mode = 'ALLOW_INVALID_DATES'")
DBInterface.execute(conn, "CREATE TABLE invalid_date_check (id INT, d DATE, t DATETIME)")
DBInterface.execute(conn, "INSERT INTO invalid_date_check VALUES (1, '2020-01-02', '2020-01-02 03:04:05'), (2, NULL, NULL), (3, '2020-00-00', '2020-00-00 10:00:00'), (4, '2020-02-31', '2020-02-31 10:00:00')")
DBInterface.execute(conn, "SET SESSION sql_mode = DEFAULT")
for kw in ((;), (iterate_rows=true,))
    @test isequal(columntable(DBInterface.execute(conn, "select d, t from invalid_date_check where id <= 2 order by id"; kw...)),
        (d=[Date(2020, 1, 2), missing], t=[DateTime(2020, 1, 2, 3, 4, 5), missing]))
    for id in (3, 4), col in ("d", "t")
        @test_throws ArgumentError columntable(DBInterface.execute(conn, "select $col from invalid_date_check where id = $id"; kw...))
    end
end

# #393/#356: string/binary parameters longer than 8000 bytes bind with ColumnSize = 0
DBInterface.execute(conn, "CREATE TABLE big_params (id INT, t LONGTEXT CHARACTER SET utf8mb4, b LONGBLOB)")
stmt = DBInterface.prepare(conn, "INSERT INTO big_params VALUES (?, ?, ?)")
bigtext = "望"^8001
bigblob = rand(UInt8, 100_000)
DBInterface.execute(stmt, (1, bigtext, bigblob))
DBInterface.execute(stmt, (2, "short", UInt8[]))
DBInterface.close!(stmt)
ret = DBInterface.execute(conn, "select * from big_params order by id") |> columntable
@test ret.t == [bigtext, "short"]
@test ret.b == [bigblob, UInt8[]]
@test (DBInterface.execute(conn, "select id from big_params where t = ?", (bigtext,)) |> columntable).id == [1]

@testset "Owned row values" begin
    cursor = DBInterface.execute(conn, "select t, b from big_params order by id"; iterate_rows=true)
    row, state = iterate(cursor)
    text = Tables.getcolumn(row, :t)
    blob = Tables.getcolumn(row, :b)
    other = Tables.getcolumn(row, :b)
    @test text == bigtext
    @test blob == bigblob
    @test blob !== other
    # One owned result should require one payload-sized allocation.
    @test (@allocated Tables.getcolumn(row, :b)) < 3 * length(bigblob) ÷ 2
    nextrow, _ = iterate(cursor, state)
    @test Tables.getcolumn(nextrow, :t) == "short"
    @test isempty(Tables.getcolumn(nextrow, :b))
    @test text == bigtext
    @test blob == bigblob
    DBInterface.close!(cursor)
    other[1] ⊻= 0xff
    @test blob == bigblob
    @test text == bigtext
end

# TIME values keep their fractional seconds (SQL_TIME_STRUCT has none), and times that are not a time of day raise
DBInterface.execute(conn, "CREATE TABLE time_check (id INT, t TIME(6), u TIME NOT NULL)")
DBInterface.execute(conn, "INSERT INTO time_check VALUES (1, '12:34:56.789123', '00:00:00'), (2, '23:59:59.999999', '23:59:59'), (3, NULL, '08:00:00')")
for kw in ((;), (iterate_rows=true,))
    local ret = DBInterface.execute(conn, "select t, u from time_check order by id"; kw...) |> columntable
    @test isequal(ret, (t=Union{Missing, Time}[Time(12, 34, 56, 789, 123), Time(23, 59, 59, 999, 999), missing], u=Time[Time(0), Time(23, 59, 59), Time(8)]))
end
DBInterface.execute(conn, "INSERT INTO time_check VALUES (4, '-01:00:00', '24:00:00')")
for kw in ((;), (iterate_rows=true,))
    @test_throws ArgumentError DBInterface.execute(conn, "select t from time_check where id = 4"; kw...) |> columntable
    @test_throws ArgumentError DBInterface.execute(conn, "select u from time_check where id = 4"; kw...) |> columntable
end
@test ODBC.parsetime(b"7:05") == Time(7, 5)
@test ODBC.parsetime(b"01:02:03.1234567891") == Time(1, 2, 3, 123, 456, 789)
for bad in (b"", b"12", b"12:3", b"123:00:00", b"12:00:00.", b"12:00:00 ", b"12:60:00", b"838:59:59")
    @test ODBC.parsetime(bad) === nothing
end

# #337: a failing SQLGetData (here: no row fetched yet, 24000 from the driver manager) raises instead of returning garbage
cursor = DBInterface.execute(conn, "select * from Employee"; iterate_rows=true)
@test_throws ErrorException ODBC.getdata(cursor.stmt, 1, cursor.bindings[1])

# #330/#334/#342/#333: ODBC.load of AbstractString, unsigned integer, all-missing and Float32/Float64 columns
tbl = (a=[SubString("hello", 1, 3), SubString("world", 2, 4)], b=UInt8[1, 2], c=UInt16[3, 4], d=UInt32[5, 6], e=UInt64[7, 8],
       f=[missing, missing], g=Float32[1.5, 2.5], h=Float64[3.5, 4.5])
ODBC.load(tbl, conn, "load_types")
ret = DBInterface.execute(conn, "select * from load_types") |> columntable
@test isequal(ret, (a=["hel", "orl"], b=UInt8[1, 2], c=UInt16[3, 4], d=UInt32[5, 6], e=UInt64[7, 8], f=[missing, missing], g=Float32[1.5, 2.5], h=[3.5, 4.5]))
# unsigned columns are created unsigned, so values past the signed range load (TINYINT failed at 200)
tbl = (a=UInt8[200, 255], b=UInt16[40000, 65535], c=UInt32[3_000_000_000, typemax(UInt32)], d=UInt64[UInt64(2)^63, typemax(UInt64)])
ODBC.load(tbl, conn, "load_unsigned")
@test columntable(DBInterface.execute(conn, "select * from load_unsigned")) == tbl
@test (DBInterface.execute(conn, "select ? as a, ? as b", (typemax(UInt16), typemax(UInt32))) |> columntable) == (a=[typemax(UInt16)], b=[typemax(UInt32)])
# parameters declare a SQL type that holds every value of the unsigned type
@test ODBC.bindtypes(UInt8(200)) == (ODBC.API.SQL_C_UTINYINT, ODBC.API.SQL_SMALLINT)
@test ODBC.bindtypes(UInt16(40000)) == (ODBC.API.SQL_C_USHORT, ODBC.API.SQL_INTEGER)
@test ODBC.bindtypes(UInt32(3_000_000_000)) == (ODBC.API.SQL_C_ULONG, ODBC.API.SQL_BIGINT)

# unsigned columns read as unsigned integers: the signed C types wrapped values past typemax (TINYINT UNSIGNED 200 was -56)
DBInterface.execute(conn, "CREATE TABLE unsigned_check (id INT, a TINYINT UNSIGNED, b SMALLINT UNSIGNED, c INT UNSIGNED, d BIGINT UNSIGNED, e TINYINT UNSIGNED NOT NULL)")
DBInterface.execute(conn, "INSERT INTO unsigned_check VALUES (1, 200, 65535, 4294967295, 18446744073709551615, 255), (2, NULL, NULL, NULL, NULL, 0)")
for kw in ((;), (iterate_rows=true,))
    local ret = DBInterface.execute(conn, "select a, b, c, d, e from unsigned_check order by id"; kw...) |> columntable
    @test isequal(ret, (a=Union{Missing, UInt8}[200, missing], b=Union{Missing, UInt16}[65535, missing],
        c=Union{Missing, UInt32}[4294967295, missing], d=Union{Missing, UInt64}[18446744073709551615, missing], e=UInt8[255, 0]))
end

# strings and blobs round trip exactly in both fetch modes: empty values and NULs are data, not terminators
DBInterface.execute(conn, "CREATE TABLE nul_check (id INT, s VARCHAR(20), t TEXT, b VARBINARY(10))")
DBInterface.execute(conn, "INSERT INTO nul_check VALUES (1, 'abc', REPEAT('x', 60000), X'610062'), (2, '', '', X''), (3, 'a\\0', 'x\\0\\0', X'00'), (4, NULL, NULL, NULL)")
for kw in ((;), (iterate_rows=true,))
    local ret = DBInterface.execute(conn, "select id, s, b from nul_check order by id"; kw...) |> columntable
    @test isequal(ret.s, ["abc", "", "a\0", missing])
    @test isequal(ret.b, [UInt8[0x61, 0x00, 0x62], UInt8[], UInt8[0x00], missing])
    ret = DBInterface.execute(conn, "select id, t from nul_check order by id"; kw...) |> columntable
    @test isequal(ret.t, ["x"^60000, "", "x\0\0", missing])
end

# column sizes count characters, so multi-byte text must still fit the columnar fetch buffers
DBInterface.execute(conn, "CREATE TABLE utf8_check (id INT, s VARCHAR(5) CHARACTER SET utf8mb4)")
DBInterface.execute(conn, "INSERT INTO utf8_check VALUES (1, 'ééééé'), (2, 'abcde'), (3, '日本語テキ'), (4, '😀😀😀😀😀'), (5, NULL), (6, 'x')")
@test DBInterface.execute(conn, "select s from utf8_check") isa ODBC.Cursor{true}
for kw in ((;), (iterate_rows=true,))
    local ret = DBInterface.execute(conn, "select s from utf8_check order by id"; kw...) |> columntable
    @test isequal(ret.s, ["ééééé", "abcde", "日本語テキ", "😀😀😀😀😀", missing, "x"])
end
# the driver leaves a non-NULL BIT value's indicator unwritten in a columnar fetch; freed
# memory holding SQL_NULL_DATA (-1) must not turn it into `missing`
DBInterface.execute(conn, "CREATE TABLE bit_check (id INT, b BIT(1))")
DBInterface.execute(conn, "INSERT INTO bit_check SELECT seq, seq % 2 FROM seq_1_to_1000")
for _ in 1:20
    # freed blocks the size of the 1000-row indicator array, and of small ones
    local junk = ([fill(-1, 1000) for _ in 1:100], [fill(-1, n) for n in 1:8 for _ in 1:20_000])
    junk = nothing
    GC.gc(true)
    @test isequal(columntable(DBInterface.execute(conn, "select b from bit_check order by id")).b, isodd.(1:1000))
end

# a value longer than its column buffer is reported, not read past the buffer
@test occursin("6-byte value for a 5-byte column buffer", try ODBC.truncatedvalue(:s, 6, 6) catch e; e.msg end)

# a value the driver cannot convert fails the columnar fetch, as it fails a row-by-row fetch, instead of reading as
# whatever the buffer held: MariaDB TIME '25:00:00' does not fit SQL_TIME_STRUCT, and the block fetch returns SQL_SUCCESS
# with the row marked SQL_ROW_ERROR
DBInterface.execute(conn, "CREATE TABLE row_error_check (id INT, t TIME)")
DBInterface.execute(conn, "INSERT INTO row_error_check VALUES (1, '05:00:00'), (2, '25:00:00'), (3, '06:00:00')")
for kw in ((;), (iterate_rows=true,))
    @test_throws Exception DBInterface.execute(conn, "select t from row_error_check order by id"; kw...) |> columntable
end
@test (DBInterface.execute(conn, "select t from row_error_check where id <> 2 order by id") |> columntable).t == [Time(5), Time(6)]
# the row status check, with a stand-in statement
struct StatusStatement end
ODBC.API.diagnostics(::StatusStatement) = "22007: injected"
@test ODBC.checkrowstatus(StatusStatement(), UInt16[0, 6, 0], 3) === nothing # SQL_ROW_SUCCESS_WITH_INFO rows are data
@test ODBC.checkrowstatus(StatusStatement(), UInt16[0, 0, 5], 2) === nothing # statuses past the fetched rows are ignored
@test ODBC.checkrowstatus(StatusStatement(), nothing, 3) === nothing
err = try
    ODBC.checkrowstatus(StatusStatement(), UInt16[0, 5, 5], 3, 10)
catch e
    e
end
@test err isa ErrorException && err.msg == "row 12: the driver reported an error converting this row; 22007: injected"

# #385: DBInterface.execute(f, ...) closes the cursor through DBInterface.close!(::ODBC.Cursor)
@test DBInterface.execute(columntable, conn, "select 1 as x").x == [1]
stmt = DBInterface.prepare(conn, "select 2 as x")
@test DBInterface.execute(columntable, stmt).x == [2]
@test DBInterface.execute(columntable, stmt).x == [2]
DBInterface.close!(stmt)


# a columnar result whose buffers exceed ODBC.FETCH_BUFFER_BYTES is fetched in batches of rows: buffers are sized for the
# declared column length, so one VARCHAR(10000) column of short strings needed 40 kB per row for the whole result
DBInterface.execute(conn, "CREATE TABLE batch_check (id INT NOT NULL, n INT, s VARCHAR(1000) CHARACTER SET utf8mb4, d DATE, w VARCHAR(10000))")
DBInterface.execute(conn, "INSERT INTO batch_check SELECT seq, IF(seq % 7 = 0, NULL, seq), IF(seq % 5 = 0, NULL, REPEAT('é', seq % 9)), IF(seq % 3 = 0, NULL, '2020-01-01' + INTERVAL seq DAY), 'w' FROM seq_1_to_20000")
fetch_batch_check() = columntable(DBInterface.execute(conn, "select id, n, s, d from batch_check where id <= 1000 order by id"))
let default = ODBC.FETCH_BUFFER_BYTES[]
    try
        ODBC.FETCH_BUFFER_BYTES[] = 100_000 # about 24 rows per batch
        local ret = fetch_batch_check()
        @test ret.id == 1:1000
        @test isequal(ret.n, [i % 7 == 0 ? missing : i for i in 1:1000])
        @test isequal(ret.s, [i % 5 == 0 ? missing : "é"^(i % 9) for i in 1:1000])
        @test isequal(ret.d, [i % 3 == 0 ? missing : Date(2020, 1, 1) + Day(i) for i in 1:1000])
        @test isequal(fetch_batch_check(), ret)
        # a row error in a later batch names its row in the whole result
        DBInterface.execute(conn, "CREATE TABLE batch_error_check (id INT, t TIME)")
        DBInterface.execute(conn, "INSERT INTO batch_error_check SELECT seq, IF(seq = 900, '25:00:00', '01:00:00') FROM seq_1_to_1000")
        err = try
            DBInterface.execute(conn, "select t from batch_error_check order by id") |> columntable
        catch e
            e
        end
        # an ErrorException is the driver's row error; TIME values parsed by ODBC.jl raise an ArgumentError instead
        @test err isa Exception
        err isa ErrorException && @test startswith(err.msg, "row 900:")
    finally
        ODBC.FETCH_BUFFER_BYTES[] = default
    end
end
fetch_wide() = columntable(DBInterface.execute(conn, "select w from batch_check"))
@test length(fetch_wide().w) == 20000
@test (@allocated fetch_wide()) < 4 * ODBC.FETCH_BUFFER_BYTES[] # 20000 rows x 40 kB = 800 MB in one batch

# a DateTime parameter declares millisecond precision: SQL Server rejects fractional seconds beyond its DecimalDigits
stmt = DBInterface.prepare(conn, "select ? as value")
@test ODBC.decimaldigits(ODBC.Binding(stmt.stmt, DateTime(2020, 1, 2, 3, 4, 5, 678), 1).value) == 3
DBInterface.close!(stmt)

@testset "Polling delay and initial parameter length" begin
    # After the initial yields, a poll must actually wait for the timer.
    @test (@elapsed ODBC.API.asyncwait(101)) >= 0.001
    @test (@elapsed ODBC.API.asyncwait(1000)) >= 0.05
    stmt = DBInterface.prepare(conn, "select ? as value")
    for value in ("abc", "望", UInt8[0x00, 0xff], Int32(42), missing)
        binding = ODBC.Binding(stmt.stmt, value, 1)
        @test binding.bufferlength == ODBC.bufferlength(binding.value)
        @test binding.strlen_or_indptr[1] == (ismissing(value) ? ODBC.API.SQL_NULL_DATA : binding.bufferlength)
    end
    DBInterface.close!(stmt)
end

DBInterface.close!(conn)

if haskey(ENV, "ODBC_TEST_SQLSERVER")
    include("sqlserver.jl")
end
