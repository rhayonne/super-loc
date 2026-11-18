alter table public."Messages" drop constraint if exists "Messages_sender_id_fkey";
alter table public."Messages" drop constraint if exists "Messages_recipient_id_fkey";

alter table public."Messages"
  add constraint "Messages_sender_id_fkey"
  foreign key (sender_id) references public."Users_Client"(id) on delete cascade;

alter table public."Messages"
  add constraint "Messages_recipient_id_fkey"
  foreign key (recipient_id) references public."Users_Client"(id) on delete cascade;
