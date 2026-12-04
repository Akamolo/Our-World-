-- ПОВНИЙ скрипт: база + кінозал + список фільмів. Запускається цілком і повторно.
-- УВАГА: стирає й створює таблиці наново (статистика песика, обране й список фільмів обнуляться).
-- Не клади цей файл у публічний репозиторій: тут PIN.
-- Можна запускати повторно: спершу все прибирається, потім створюється наново.
-- Не клади цей файл у публічний репозиторій (тут PIN).

create extension if not exists pgcrypto with schema extensions;

drop function if exists check_pin(text), get_state(text), feed(text,text), list_reasons(text), add_reason(text,text), toggle_fav(text,bigint), set_video(text,text), get_video(text), list_watch(text), add_watch(text,text,text,text), toggle_watched(text,bigint), _auth(text), _tick(), _state() cascade;
drop table if exists app_settings, pin_fails, pet_state, love_reasons, cinema_room, watchlist cascade;

create table app_settings(id int primary key default 1, password_hash text not null);
create table pin_fails(failed_at timestamptz default now());
create table pet_state(
  id int primary key default 1, streak int default 0, best int default 0, xp int default 0,
  last_day date, sad boolean default false, cur_day date,
  a_today boolean default false, b_today boolean default false,
  tot_a int default 0, tot_b int default 0);
create table love_reasons(id bigserial primary key, body text not null, category text default 'Те, що я хочу тобі сказати', is_fav boolean default false);

alter table app_settings enable row level security;
alter table pin_fails enable row level security;
alter table pet_state enable row level security;
alter table love_reasons enable row level security;

insert into app_settings(id,password_hash) values (1, extensions.crypt('221026', extensions.gen_salt('bf')));
insert into pet_state(id) values (1);
insert into love_reasons(category,body) values
('За що я тебе кохаю','Тому що навіть звичайний день із тобою стає особливим'),
('За що я тебе кохаю','Тому що поруч із тобою мені спокійно'),
('Наші моменти','Тому що ми вміємо мовчати разом і нам не незручно'),
('Твої особливості','Тому що ти смієшся так, що я забуваю, про що говорив'),
('Твої особливості','Тому що ти — це ти, і цього досить'),
('Те, що я хочу тобі сказати','Дякую, що ти є в моєму житті'),
('Наші моменти','Тому що з тобою я хочу пам’ятати кожну дрібницю'),
('Наше майбутнє','Тому що я бачу нас разом, і мені це подобається'),
('Те, що я хочу тобі сказати','Ти — моє улюблене «додому»'),
('Наше майбутнє','Тому що попереду ще дуже багато наших днів');

create function _auth(p text) returns void language plpgsql security definer set search_path=public,extensions as $$
begin
  if not exists(select 1 from app_settings where id=1 and password_hash=crypt(p,password_hash)) then raise exception 'bad pin'; end if;
end$$;

create function _tick() returns void language plpgsql security definer set search_path=public as $$
declare d date:=(now() at time zone 'Europe/Kyiv')::date;
begin
  update pet_state set streak=0, sad=true where id=1 and streak>0 and last_day < d-1;
  update pet_state set a_today=false, b_today=false, cur_day=d where id=1 and cur_day is distinct from d;
end$$;

create function _state() returns json language sql security definer set search_path=public as $$
  select json_build_object('streak',streak,'best',best,'xp',xp,'sad',sad,'a',a_today,'b',b_today,'tot_a',tot_a,'tot_b',tot_b) from pet_state where id=1 $$;

revoke execute on function _auth(text), _tick(), _state() from public, anon, authenticated;

create function check_pin(p text) returns boolean language plpgsql security definer set search_path=public,extensions as $$
declare ok boolean;
begin
  if (select count(*) from pin_fails where failed_at > now()-interval '10 minutes') >= 15 then raise exception 'locked'; end if;
  ok := exists(select 1 from app_settings where id=1 and password_hash=crypt(p,password_hash));
  if not ok then insert into pin_fails default values; end if;
  return ok;
end$$;

create function get_state(p text) returns json language plpgsql security definer set search_path=public as $$
begin perform _auth(p); perform _tick(); return _state(); end$$;

create function feed(p text, w text) returns json language plpgsql security definer set search_path=public as $$
declare d date:=(now() at time zone 'Europe/Kyiv')::date; s pet_state;
begin
  perform _auth(p); perform _tick();
  select * into s from pet_state where id=1 for update;
  if w='a' and not s.a_today then update pet_state set a_today=true, tot_a=tot_a+1, xp=xp+5 where id=1;
  elsif w='b' and not s.b_today then update pet_state set b_today=true, tot_b=tot_b+1, xp=xp+5 where id=1; end if;
  select * into s from pet_state where id=1;
  if s.a_today and s.b_today and s.last_day is distinct from d then
    update pet_state set streak = case when last_day = d-1 then streak+1 else 1 end, last_day=d, sad=false, xp=xp+20 where id=1;
    update pet_state set best=greatest(best,streak) where id=1;
  end if;
  return _state();
end$$;

create function list_reasons(p text) returns setof love_reasons language plpgsql security definer set search_path=public as $$
begin perform _auth(p); return query select * from love_reasons order by id; end$$;

create function add_reason(p text, t text) returns love_reasons language plpgsql security definer set search_path=public as $$
declare r love_reasons;
begin perform _auth(p); insert into love_reasons(body) values (left(t,160)) returning * into r; return r; end$$;

create function toggle_fav(p text, i bigint) returns void language plpgsql security definer set search_path=public as $$
begin perform _auth(p); update love_reasons set is_fav = not is_fav where id=i; end$$;

grant execute on function check_pin(text), get_state(text), feed(text,text), list_reasons(text), add_reason(text,text), toggle_fav(text,bigint) to anon;


-- кінозал і список фільмів
create table if not exists cinema_room(id int primary key default 1, url text);
insert into cinema_room(id) values (1) on conflict do nothing;
create table if not exists watchlist(id bigserial primary key, title text not null, url text, added_by text, is_watched boolean default false);
alter table cinema_room enable row level security;
alter table watchlist enable row level security;

create or replace function set_video(p text, u text) returns void language plpgsql security definer set search_path=public as $$
begin perform _auth(p); update cinema_room set url=u where id=1; end$$;
create or replace function get_video(p text) returns text language plpgsql security definer set search_path=public as $$
declare r text;
begin perform _auth(p); select url into r from cinema_room where id=1; return r; end$$;
create or replace function list_watch(p text) returns setof watchlist language plpgsql security definer set search_path=public as $$
begin perform _auth(p); return query select * from watchlist order by is_watched, id; end$$;
create or replace function add_watch(p text, t text, u text, w text) returns watchlist language plpgsql security definer set search_path=public as $$
declare r watchlist;
begin perform _auth(p); insert into watchlist(title,url,added_by) values (left(t,80), nullif(left(u,500),''), w) returning * into r; return r; end$$;
create or replace function toggle_watched(p text, i bigint) returns void language plpgsql security definer set search_path=public as $$
begin perform _auth(p); update watchlist set is_watched = not is_watched where id=i; end$$;

grant execute on function set_video(text,text), get_video(text), list_watch(text), add_watch(text,text,text,text), toggle_watched(text,bigint) to anon;

notify pgrst, 'reload schema';
