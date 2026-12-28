create schema if not exists yawmi_secure;
revoke all on schema yawmi_secure from public;
grant usage on schema yawmi_secure to anon, authenticated;
create table yawmi_secure.events (
 seq bigint generated always as identity primary key,
 book text not null check (book ~ '^[0-9a-f]{64}$'),
 id text not null check (id ~ '^[0-9a-z]{1,40}$'),
 body jsonb not null check (jsonb_typeof(body) = 'object' and octet_length(body::text) <= 16000 and body->>'id' = id),
 unique(book,id)
);
create index yawmi_secure_events_book_seq on yawmi_secure.events(book,seq);
create table yawmi_secure.deleted_books (book text primary key check (book ~ '^[0-9a-f]{64}$'));
create function yawmi_secure.request_book() returns text language sql stable security invoker set search_path='' as $$
 select case when token ~ '^[0-9a-f]{64}$' then encode(sha256(convert_to(token,'UTF8')),'hex') else null end
 from (select coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb->>'x-yawmi-token' as token) t
$$;
revoke all on function yawmi_secure.request_book() from public;
grant execute on function yawmi_secure.request_book() to anon,authenticated;
alter table yawmi_secure.events enable row level security;
alter table yawmi_secure.deleted_books enable row level security;
create policy own_event_read on yawmi_secure.events for select to anon,authenticated using (book = (select yawmi_secure.request_book()));
create policy own_event_insert on yawmi_secure.events for insert to anon,authenticated with check (book = (select yawmi_secure.request_book()) and not exists(select 1 from yawmi_secure.deleted_books d where d.book = events.book));
create policy own_event_delete on yawmi_secure.events for delete to anon,authenticated using (book = (select yawmi_secure.request_book()));
create policy own_tombstone_read on yawmi_secure.deleted_books for select to anon,authenticated using (book = (select yawmi_secure.request_book()));
create policy own_tombstone_insert on yawmi_secure.deleted_books for insert to anon,authenticated with check (book = (select yawmi_secure.request_book()));
grant select,insert,delete on yawmi_secure.events to anon,authenticated;
grant select,insert on yawmi_secure.deleted_books to anon,authenticated;
grant usage,select on sequence yawmi_secure.events_seq_seq to anon,authenticated;
create function public.yawmi_v2_push(p_events jsonb) returns integer language plpgsql security invoker set search_path='' as $$
declare b text := yawmi_secure.request_book(); n integer;
begin
 if b is null then raise exception 'invalid sync code'; end if;
 perform pg_advisory_xact_lock(hashtextextended(b,0));
 if exists(select 1 from yawmi_secure.deleted_books where book=b) then raise exception 'book deleted'; end if;
 if p_events is null or jsonb_typeof(p_events) <> 'array' or jsonb_array_length(p_events)>200 then raise exception 'invalid events'; end if;
 if exists(select 1 from jsonb_array_elements(p_events) e where coalesce(e->>'id','') !~ '^[0-9a-z]{1,40}$' or jsonb_typeof(e->'at') is distinct from 'string' or jsonb_typeof(e->'t') is distinct from 'string' or octet_length(e::text)>16000) then raise exception 'invalid event'; end if;
 with ins as (insert into yawmi_secure.events(book,id,body) select b,e->>'id',e from jsonb_array_elements(p_events) e on conflict(book,id) do nothing returning 1)
 select count(*) into n from ins;
 return n;
end $$;
create function public.yawmi_v2_pull(p_after bigint) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare b text := yawmi_secure.request_book(); result jsonb;
begin
 if b is null or p_after is null or p_after<0 then raise exception 'invalid request'; end if;
 if exists(select 1 from yawmi_secure.deleted_books where book=b) then raise exception 'book deleted'; end if;
 select jsonb_build_object('seq',coalesce(max(seq),p_after),'events',coalesce(jsonb_agg(body order by seq),'[]'::jsonb)) into result from (select seq,body from yawmi_secure.events where book=b and seq>p_after order by seq limit 1000) t;
 return result;
end $$;
create function public.yawmi_v2_delete() returns boolean language plpgsql security invoker set search_path='' as $$
declare b text := yawmi_secure.request_book();
begin
 if b is null then raise exception 'invalid sync code'; end if;
 perform pg_advisory_xact_lock(hashtextextended(b,0));
 delete from yawmi_secure.events where book=b;
 insert into yawmi_secure.deleted_books(book) values(b) on conflict do nothing;
 return true;
end $$;
revoke all on function public.yawmi_v2_push(jsonb),public.yawmi_v2_pull(bigint),public.yawmi_v2_delete() from public,anon,authenticated;
grant execute on function public.yawmi_v2_push(jsonb),public.yawmi_v2_pull(bigint),public.yawmi_v2_delete() to anon,authenticated;