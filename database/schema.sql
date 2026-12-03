-- UMKMAJU - jalankan seluruh file ini di SQL Editor (Supabase)
create table profiles(
  id uuid primary key references auth.users on delete cascade,
  nama_usaha text, jenis_usaha text, telepon text, alamat text, nama_bank text, atas_nama text);
create table transactions(
  id bigserial primary key,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  tanggal date not null,
  jenis text not null check (jenis in ('Pemasukan','Pengeluaran')),
  kategori text not null, keterangan text, jumlah numeric not null check (jumlah > 0));
create table esg_scores(
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  periode date not null, nilai int not null, kategori text not null,
  primary key (user_id, periode));
create table point_history(
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  periode date not null, poin int not null,
  primary key (user_id, periode));
create table redemptions(
  id bigserial primary key,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  poin int not null check (poin > 0), tipe text not null check (tipe in ('voucher','tunai')),
  created_at timestamptz default now());
create table articles(
  id bigserial primary key, jenis text check (jenis in ('Perkembangan UMKM','Peraturan Perpajakan')),
  judul text, ringkasan text, tanggal date, url text);

alter table profiles enable row level security;
alter table transactions enable row level security;
alter table esg_scores enable row level security;
alter table point_history enable row level security;
alter table redemptions enable row level security;
alter table articles enable row level security;
create policy own on profiles for all using (id = auth.uid()) with check (id = auth.uid());
create policy own on transactions for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy own on esg_scores for select using (user_id = auth.uid());
create policy own on point_history for select using (user_id = auth.uid());
create policy own on redemptions for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy baca on articles for select using (true);

-- Profil dibuat otomatis saat daftar
create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, nama_usaha) values (new.id, new.raw_user_meta_data->>'nama_usaha');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

-- Hitung nilai ESG & poin satu bulan. CATATAN: rumus ini hanya contoh sederhana, ganti sesuai metodologi ESG Anda.
create function hitung_esg(p_periode date) returns int language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p date := date_trunc('month', p_periode)::date;
  n int; masuk numeric; gaji numeric; lis numeric; v int; kat text; poin int;
begin
  select count(*), coalesce(sum(jumlah) filter (where jenis='Pemasukan'),0),
         coalesce(sum(jumlah) filter (where kategori='Gaji'),0),
         coalesce(sum(jumlah) filter (where kategori='Listrik'),0)
    into n, masuk, gaji, lis from transactions where user_id = uid and date_trunc('month', tanggal) = p;
  v := least(100, 20 + least(n,20)*2
        + case when masuk>0 and gaji/masuk between 0.1 and 0.4 then 20 else 0 end
        + case when masuk>0 and lis/masuk < 0.05 then 20 else 0 end
        + case when n>=7 then 10 else 0 end);
  kat := case when v>=85 then 'Outstanding' when v>=65 then 'Excellent' when v>=45 then 'Good' when v>=25 then 'Partial' else 'Poor' end;
  poin := case kat when 'Outstanding' then 100 when 'Excellent' then 75 when 'Good' then 50 else 0 end;
  insert into esg_scores(user_id,periode,nilai,kategori) values (uid,p,v,kat)
    on conflict (user_id,periode) do update set nilai=excluded.nilai, kategori=excluded.kategori;
  insert into point_history(user_id,periode,poin) values (uid,p,poin)
    on conflict (user_id,periode) do update set poin=excluded.poin;
  return v;
end $$;

insert into articles(jenis,judul,ringkasan,tanggal) values
 ('Perkembangan UMKM','[JUDUL BERITA]','[RINGKASAN SINGKAT]',current_date),
 ('Peraturan Perpajakan','[JUDUL BERITA]','[RINGKASAN SINGKAT]',current_date);

-- Izin akses API (wajib di proyek Supabase baru)
grant usage on schema public to anon, authenticated;
grant select on articles to anon, authenticated;
grant select, insert, update, delete on profiles, transactions, redemptions to authenticated;
grant select on esg_scores, point_history to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function hitung_esg(date) to authenticated;
