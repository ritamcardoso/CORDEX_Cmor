program read_wrfout
!
! Variable-calendar version (f90_src_varcalendar) of f90_src/RCM_sfc_snm.f90, made by
! tools/make_varcalendar.py: for each year yeari..yearf, only the time steps inside the
! simulation period sim_start..sim_end of the grid ini (time_chunk, set_time_step).
! Change f90_src/RCM_sfc_snm.f90 and rerun tools/make_varcalendar.py rather than this file.
!
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 10
nzt = nz + 1
nhours = 24


! --- Main Processing Loops ---
allocate(wrfv2D(nlon,nlat))
allocate(outvar(nlon,nlat), outvar_i(nlon,nlat))
allocate(acc_melt(nlon,nlat), acc_pond(nlon,nlat))

it = 0
!
loop_year: do vc_year = yeari, yearf
  ! the part of the year inside sim_start..sim_end (nothing to do if none)
  if (.not. time_chunk(vc_year, 1, .true.)) cycle loop_year
  year = vc_year

  write(ayear, '(i4)') year
 !
!
  if(it == 0)then
    write(ayeari,'(i4)')year
    issh=0

  ! Compute time length and allocate time sensitive variables
    if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
    else
      days = days1
      mydays = 365
    endif

    allocate(ttime(ntime))
    allocate(bdtime(2, ntime))
    allocate(outvar_h(nlon, nlat, ntime))
  endif

  ! Loop over months
  ! Loop over the files of the chunk: set_time_step sets year, month, day, hour,
  ! ayear, amonth, aday, ahour and infile
  loop_hour: do vc_ifl = 1, vc_nfiles
    call set_time_step(vc_ifl)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read wrf var
!
        status=nf90_inq_varid(ncid,wrfvar,varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,wrfv2D,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))
!
        ! noahmp_acc_dt = 60 (grid ini; noahmp_output = 3 in the run): ACSNMELT + ACPONDING, the melt
        ! of the hour before this file, instead of the change of ACSNOM
        acc_hour = (noahmp_acc_dt == 60.d0)
        if (acc_hour) then
          call read_field(ncid, infile, 'ACSNMELT', acc_melt)
          call read_field(ncid, infile, 'ACPONDING', acc_pond)
        endif
!
        status=nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
! Compute variable
!
        if(it == 0)then
          it=it+1
!
          outvar_i=wrfv2D

          cycle loop_hour
        endif

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 0.5
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        call calc_snm

        outvar_h(:,:,issh)=outvar(:,:)
!
      enddo loop_hour  ! end of the files of the chunk

  write(ayearf, '(i4)') year

  call write_output              ! one file per year (chunk)
enddo loop_year
!
contains
!
!----------------------------------------------------------------------------------------------------------------------
!
subroutine calc_snm
!
outvar=huge_val                  ! CORDEX-CMIP6: missing where there is no land (was 0)
do iy=1,nlat
  do ix=1,nlon
    if(landmask(ix,iy) >0.)then
      if (acc_hour) then
        outvar(ix,iy)=(acc_melt(ix,iy)+acc_pond(ix,iy))/3600.
        if (outvar(ix,iy) > 0.) snm_acc_seen = .true.
        if (wrfv2D(ix,iy) > outvar_i(ix,iy)) snm_tot_seen = .true.
      else
        outvar(ix,iy)=(wrfv2D(ix,iy)-outvar_i(ix,iy))/3600.
      endif
    endif
    outvar_i(ix,iy)=wrfv2D(ix,iy)
  enddo
enddo
!
end subroutine calc_snm
!
!
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

! noahmp_acc_dt = 60 but ACSNMELT + ACPONDING never > 0 where ACSNOM grew: no Noah-MP accumulations
if (snm_tot_seen .and. .not. snm_acc_seen) then
  print *, 'ERROR: noahmp_acc_dt = 60 in the grid ini, but ACSNMELT/ACPONDING are 0 where ACSNOM grew:'
  print *, '       the run had noahmp_output = 1 (no Noah-MP accumulations)? Set noahmp_acc_dt = 0.'
  stop 93
endif

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
call resample_output        ! output step: outstep of the header (hours; 0 = wp_step of the grid ini)
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_range(ttime,ntime))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h = outvar_h * factor

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
